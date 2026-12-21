import AVFoundation
import Combine
import VideoToolbox
import ImageIO

@MainActor
final class PreviewAssistDisplay: ObservableObject {
    @Published var simulation: (image: CGImage, transform: CGAffineTransform, key: String, compensation: Double)?
    @Published var frame: (image: CGImage, transform: CGAffineTransform, time: TimeInterval)?
}

// MARK: - Camera Manager

/// 相机管理器
/// 管理 AVCaptureSession 和处理相机权限，支持实时帧捕获用于测光
@MainActor
final class CameraManager: NSObject, ObservableObject {

    // MARK: - Published Properties

    /// 相机权限状态
    @Published private(set) var authorizationStatus: AVAuthorizationStatus = .notDetermined

    /// 是否有权限访问相机
    @Published private(set) var hasPermission: Bool = false

    /// 是否正在运行
    @Published private(set) var isRunning: Bool = false

    /// 错误信息
    @Published private(set) var error: CameraError?

    @Published private(set) var rangefinder = RangefinderReading()
    @Published private(set) var rangefinderStatus = String(localized: "正在连接 LiDAR")
    @Published private(set) var supportsLiDAR = false
    @Published private(set) var hasVideoFrames = false
    @Published private(set) var isPreviewing = false
    @Published private(set) var previewRevision = 0
    private var startupRequestedAt: TimeInterval?
    private var previewRecovery = CameraPreviewRecovery()
    private var acceptsDepthReadings = false
    private var depthAcceptAfter: TimeInterval = 0
    // Capture configuration is owned exclusively by sessionQueue, never the main actor.
    nonisolated(unsafe) private var depthDataOutput: AVCaptureDepthDataOutput?
    nonisolated(unsafe) private var depthReceiver: LiDARDepthReceiver?
    nonisolated(unsafe) private var startupRecovery = CameraStartupRecovery()

    func toggleDistanceLock() {
        expireDistance()
        if rangefinder.isLocked {
            // Only frames captured after unlocking may become the next live reading.
            depthAcceptAfter = ProcessInfo.processInfo.systemUptime
        }
        rangefinder.toggleLock()
    }

    func expireDistance() {
        if let frame = assistDisplay.frame, ProcessInfo.processInfo.systemUptime - frame.time > 0.5 {
            assistDisplay.frame = nil
        }
        if let zoneReading, ProcessInfo.processInfo.systemUptime - zoneReading.time > 0.5 {
            self.zoneFrame = nil
        }
        rangefinder.expire(at: ProcessInfo.processInfo.systemUptime)
        guard let startedAt = startupRequestedAt, error == nil else { return }
        let elapsed = ProcessInfo.processInfo.systemUptime - startedAt
        switch previewRecovery.check(elapsed: elapsed, hasVideo: hasVideoFrames, isPreviewing: isPreviewing) {
        case .none: break
        case .reconnect:
            previewRevision += 1
        case .showFailure:
            error = .configurationFailed(hasVideoFrames
                ? String(localized: "已收到相机画面，但预览连接失败，请点击重试。")
                : String(localized: "相机启动超时，尚未收到视频画面，请点击重试。"))
        }
    }

    func previewDidChange(_ visible: Bool) {
        #if DEBUG
        print("[LightMeter camera] previewing=\(visible)")
        #endif
        guard startupRequestedAt != nil else { return }
        isPreviewing = visible
    }

    // MARK: - Properties

    /// 相机会话
    nonisolated(unsafe) let session = AVCaptureSession()

    /// 视频输入设备
    nonisolated(unsafe) private var videoDeviceInput: AVCaptureDeviceInput?

    /// 视频数据输出（用于捕获实时帧进行测光）
    nonisolated(unsafe) private var videoDataOutput: AVCaptureVideoDataOutput?

    /// 会话队列
    nonisolated private let sessionQueue = DispatchQueue(label: "com.lightmeter.session.queue")

    /// 视频输出队列（用于处理帧数据）
    nonisolated private let videoOutputQueue = DispatchQueue(label: "com.lightmeter.video.output", qos: .userInitiated)

    // Protect frame timing and assist scheduling across capture, rendering and UI queues.
    nonisolated private let frameLock = NSLock()
    nonisolated(unsafe) private var lastFrameTime: TimeInterval?
    nonisolated(unsafe) private var sessionGeneration = 0

    // Only the latest sample is retained during a spot request. All accesses use frameLock.
    private struct SpotSample {
        let buffer: CVPixelBuffer
        let exposure: CameraExposureSnapshot
        let timing: FrameTiming
    }
    nonisolated(unsafe) private var spotRequest: Int?
    nonisolated(unsafe) private var spotSample: SpotSample?

    nonisolated private func setVideoOutput(_ output: AVCaptureVideoDataOutput?) {
        frameLock.withLock {
            videoDataOutput = output
            lastFrameTime = nil
            sessionGeneration += 1
            assistGeneration += 1
            spotSample = nil
            spotRequest = nil
        }
    }

    // One in-flight image, separate from the raw EV sampler and warning overlay.
    private struct Simulation: Sendable, Equatable {
        let key: String
        let compensation: Double
        let effects: FilmEffects
    }
    nonisolated(unsafe) private var simulationCrop: CGAffineTransform?
    nonisolated private let simulationQueue = DispatchQueue(label: "com.lightmeter.preview.film", qos: .userInitiated)
    nonisolated(unsafe) private var simulation: Simulation?
    nonisolated(unsafe) private var simulationBusy = false
    nonisolated(unsafe) private var simulationGeneration = 0

    func configureSimulation(key: String?, compensation: Double, effects: FilmEffects) {
        let next = key.map { Simulation(key: $0, compensation: compensation, effects: effects) }
        let crop = viewToSensor()
        let changed = frameLock.withLock {
            simulationCrop = crop
            guard simulation != next else { return false }
            simulation = next
            simulationGeneration += 1
            return true
        }
        if changed { assistDisplay.simulation = nil }
    }

    private func displaySimulation(_ image: CGImage?, settings: Simulation, generation: Int, timing: FrameTiming) {
        let crop = viewToSensor()
        let current = frameLock.withLock {
            simulationCrop = crop
            simulationBusy = false
            return generation == simulationGeneration &&
                timing.isCurrent(generation: sessionGeneration, now: ProcessInfo.processInfo.systemUptime, maxAge: 0.5)
        }
        guard current, isRunning, let image, let transform = previewTransform(image) else {
            assistDisplay.simulation = nil
            return
        }
        assistDisplay.simulation = (image, transform, settings.key, settings.compensation)
    }

    #if DEBUG
    nonisolated let metrics = CameraMetrics()
    let diagnostics = DiagnosticSession()
    var diagnosticCrop: CGAffineTransform? { viewToSensor() }
    #endif
    let assistDisplay = PreviewAssistDisplay()
    nonisolated private let assistQueue = DispatchQueue(label: "com.lightmeter.preview.assist")
    nonisolated(unsafe) private var assist: PreviewAssist?
    nonisolated(unsafe) private var assistGeneration = 0
    nonisolated(unsafe) private var assistBusy = false
    nonisolated(unsafe) private var nextAssistTime: TimeInterval = 0

    @Published private var zoneFrame: ZoneFrame?
    var zoneReading: ZoneMeteringReading? { zoneFrame?.reading }
    nonisolated(unsafe) private var zonesEnabled = false

    nonisolated(unsafe) private var zoneTransform: CGAffineTransform?

    nonisolated(unsafe) private var zoneDivisions = 3

    func setZoneMeteringEnabled(_ enabled: Bool, divisions: Int) {
        let transform = enabled ? viewToSensor() : nil
        let changed = frameLock.withLock {
            guard zonesEnabled != enabled || zoneDivisions != divisions else { return false }
            zonesEnabled = enabled
            zoneDivisions = divisions
            zoneTransform = transform
            assistGeneration += 1
            nextAssistTime = 0
            return true
        }
        if changed { zoneFrame = nil }
    }

    func captureZones() -> (frame: ZoneFrame, image: CGImage)? {
        guard isRunning, let zoneFrame, let zoneReading, zoneReading.isStable,
              viewToSensor() == zoneFrame.viewToSensor,
              zoneFrame.timing.isCurrent(generation: frameLock.withLock { sessionGeneration },
                                         now: ProcessInfo.processInfo.systemUptime, maxAge: 0.5),
              let image = zoneFrame.snapshot() else {
            meteringMessage = String(localized: "分区测光尚未稳定，请稍后重试。")
            return nil
        }
        meteringMessage = nil
        return (zoneFrame, image)
    }

    private func viewToSensor() -> CGAffineTransform? {
        guard let layer = registeredPreviewLayer, !layer.bounds.isEmpty else { return nil }
        let bounds = layer.bounds
        let origin = layer.captureDevicePointConverted(fromLayerPoint: CGPoint(x: bounds.minX, y: bounds.minY))
        let x = layer.captureDevicePointConverted(fromLayerPoint: CGPoint(x: bounds.maxX, y: bounds.minY))
        let y = layer.captureDevicePointConverted(fromLayerPoint: CGPoint(x: bounds.minX, y: bounds.maxY))
        return CGAffineTransform(a: x.x - origin.x, b: x.y - origin.y,
                                 c: y.x - origin.x, d: y.y - origin.y, tx: origin.x, ty: origin.y)
    }

    func configureAssist(mode: PreviewAssist.Mode, compensation: Double) {
        let settings = mode == .off ? nil : PreviewAssist(mode: mode, compensation: compensation)
        frameLock.withLock {
            assist = settings
            assistGeneration += 1
            nextAssistTime = 0
        }
        assistDisplay.frame = nil
    }

    private func displayAssist(_ image: CGImage?, zones: ZoneFrame?, generation: Int, time: TimeInterval) {
        // Refresh the crop on the main actor; never block video delivery on layout.
        let crop = zonesEnabled ? viewToSensor() : nil
        let current = frameLock.withLock {
            assistBusy = false
            defer { zoneTransform = crop }
            return generation == assistGeneration && crop == zoneTransform
        }
        guard current, isRunning, ProcessInfo.processInfo.systemUptime - time < 0.5 else { return }
        if let zones {
            zoneFrame = zones
            if zones.reading.isStable && meteringMessage != nil { meteringMessage = nil }
        }
        guard let image, let transform = previewTransform(image) else { return }
        assistDisplay.frame = (image, transform, time)
    }

    private func previewTransform(_ image: CGImage) -> CGAffineTransform? {
        guard let layer = registeredPreviewLayer, !layer.bounds.isEmpty else { return nil }

        // Map the sensor axes through the preview's rotation and aspect-fill crop.
        let origin = layer.layerPointConverted(fromCaptureDevicePoint: .zero)
        let x = layer.layerPointConverted(fromCaptureDevicePoint: CGPoint(x: 1, y: 0))
        let y = layer.layerPointConverted(fromCaptureDevicePoint: CGPoint(x: 0, y: 1))
        let w = CGFloat(image.width), h = CGFloat(image.height)
        let transform = CGAffineTransform(a: (x.x - origin.x) / w, b: (x.y - origin.y) / w,
                                          c: (y.x - origin.x) / h, d: (y.y - origin.y) / h,
                                          tx: origin.x, ty: origin.y)
        return transform
    }

    @Published private(set) var isMetering = false
    @Published private(set) var meteringMessage: String?
    private var measurementGeneration = 0
    private weak var registeredPreviewLayer: AVCaptureVideoPreviewLayer?

    func registerPreviewLayer(_ layer: AVCaptureVideoPreviewLayer) { registeredPreviewLayer = layer }

    // MARK: - Initialization

    override init() {
        super.init()

        if AVCaptureDevice.default(.builtInLiDARDepthCamera, for: .video, position: .back) == nil {
            rangefinderStatus = String(localized: "此设备不支持 LiDAR 测距")
        }

        // 检查当前权限状态
        authorizationStatus = AVCaptureDevice.authorizationStatus(for: .video)
        hasPermission = authorizationStatus == .authorized

        // Configure on explicit permission/start requests, after the view has appeared.
    }

    // MARK: - Public Methods

    @Published private(set) var lenses: [FinderLens] = []
    @Published private(set) var finderStatus = ""
    @Published private(set) var finderZoom: Double?
    private var finder: FinderRequest?

    func setFinder(_ request: FinderRequest?, restart: Bool) {
        guard finder != request else { return }
        finder = request
        finderStatus = ""
        finderZoom = nil
        guard hasPermission, !lenses.isEmpty else { return }
        let previous = rangefinder
        stopSession()
        if previous.isLocked { rangefinder = previous }
        supportsLiDAR = false
        sessionQueue.async { [weak self] in
            guard let self else { return }
            self.session.beginConfiguration()
            self.session.inputs.forEach { self.session.removeInput($0) }
            self.session.outputs.forEach { self.session.removeOutput($0) }
            self.videoDeviceInput = nil
            self.depthReceiver = nil
            self.depthDataOutput = nil
            self.setVideoOutput(nil)
            self.session.commitConfiguration()
        }
        if restart {
            configureSession()
            startSession()
        }
    }

    nonisolated private static func describe(_ device: AVCaptureDevice) -> FinderLens {
        let format = device.activeFormat
        let size = CMVideoFormatDescriptionGetDimensions(format.formatDescription)
        let name = device.deviceType == .builtInTelephotoCamera ? String(localized: "长焦") :
            device.deviceType == .builtInUltraWideCamera ? String(localized: "超广角") : String(localized: "广角")
        return FinderLens(id: device.uniqueID, name: name, width: Int(size.width), height: Int(size.height),
                          horizontalFOV: Double(format.videoFieldOfView), maxZoom: Double(device.maxAvailableVideoZoomFactor))
    }

    /// 请求相机权限
    func requestPermission() async {
        let status = AVCaptureDevice.authorizationStatus(for: .video)

        switch status {
        case .notDetermined:
            // 请求权限
            let granted = await AVCaptureDevice.requestAccess(for: .video)
            await MainActor.run {
                self.hasPermission = granted
                self.authorizationStatus = granted ? .authorized : .denied
            }
            if granted {
                configureSession()
            }

        case .restricted, .denied:
            await MainActor.run {
                self.hasPermission = false
                self.authorizationStatus = status
                self.error = .permissionDenied
            }

        case .authorized:
            await MainActor.run {
                self.hasPermission = true
                self.authorizationStatus = .authorized
            }
            configureSession()

        @unknown default:
            break
        }
    }

    /// 开始相机会话
    func startSession() {
        #if DEBUG
        print("[LightMeter camera] start requested; permission=\(hasPermission)")
        #endif
        guard hasPermission else {
            error = .permissionDenied
            return
        }

        acceptsDepthReadings = true
        depthAcceptAfter = ProcessInfo.processInfo.systemUptime
        error = nil
        if startupRequestedAt == nil {
            startupRequestedAt = ProcessInfo.processInfo.systemUptime
            hasVideoFrames = false
            isPreviewing = false
            previewRecovery.reset()
        }
        sessionQueue.async { [weak self] in
            guard let self = self else { return }
            // configureSession runs first on this queue. Never start an empty capture graph.
            guard self.videoDeviceInput != nil else {
                Task { @MainActor in
                    guard self.startupRequestedAt != nil else { return }
                    self.isRunning = false
                    if self.error == nil { self.error = .deviceNotFound }
                }
                return
            }
            if !self.session.isRunning {
                self.frameLock.lock()
                self.lastFrameTime = nil
                self.frameLock.unlock()
                let token = self.startupRecovery.begin()
                #if DEBUG
                print("[LightMeter camera] starting; inputs=\(self.session.inputs.count), outputs=\(self.session.outputs.count)")
                #endif
                self.session.startRunning()
                #if DEBUG
                print("[LightMeter camera] start returned; running=\(self.session.isRunning)")
                #endif
                self.checkStartupFrames(token: token)
                Task { @MainActor in
                    self.isRunning = self.session.isRunning
                }
            }
        }
    }

    /// 停止相机会话
    func stopSession() {
        zoneFrame = nil
        frameLock.withLock {
            sessionGeneration += 1
            assistGeneration += 1
        }
        assistDisplay.frame = nil
        assistDisplay.simulation = nil
        #if DEBUG
        print("[LightMeter camera] stop requested")
        #endif
        acceptsDepthReadings = false
        cancelMetering()
        rangefinder.reset()
        startupRequestedAt = nil
        hasVideoFrames = false
        isPreviewing = false
        isRunning = false
        sessionQueue.async { [weak self] in
            guard let self = self else { return }
            self.startupRecovery.stop()
            self.detachPhotoOutput()
            if self.session.isRunning {
                self.session.stopRunning()
                Task { @MainActor in
                    self.isRunning = self.session.isRunning
                }
            }
        }
    }

    // MARK: - Private Methods

    /// 配置相机会话
    private func configureSession() {
        let request = finder
        sessionQueue.async { [weak self] in
            guard let self = self else { return }
            // Permission checks and foreground transitions may configure more than once.
            guard self.videoDeviceInput == nil else { return }

            self.session.beginConfiguration()
            defer { self.session.commitConfiguration() }
            #if DEBUG
            print("[LightMeter camera] configuring")
            #endif

            // 设置会话质量
            self.session.sessionPreset = .high

            // 添加视频输入
            do {
                let devices = AVCaptureDevice.DiscoverySession(
                    deviceTypes: [.builtInWideAngleCamera, .builtInUltraWideCamera, .builtInTelephotoCamera],
                    mediaType: .video, position: .back).devices
                let options = devices.map(Self.describe)
                Task { @MainActor in self.lenses = options }
                let choice = request.flatMap { FinderLens.choose(options, gate: $0.gate, mm: $0.mm, preferred: $0.preferred) }
                try self.addVideoInput(allowLiDAR: request == nil, physical: devices.first { $0.uniqueID == choice?.id }, request: request)
                try self.addVideoDataOutput()
                self.addDepthDataOutputIfSupported()
                #if DEBUG
                print("[LightMeter camera] configured device=\(self.videoDeviceInput?.device.deviceType.rawValue ?? "none")")
                #endif
            } catch {
                // Permit a later permission/foreground retry after partial configuration.
                self.session.inputs.forEach { self.session.removeInput($0) }
                self.session.outputs.forEach { self.session.removeOutput($0) }
                self.videoDeviceInput = nil
                self.setVideoOutput(nil)
                // A depth configuration failure must not disable the regular camera.
                do {
                    try self.addVideoInput(allowLiDAR: false, request: request)
                    try self.addVideoDataOutput()
                    Task { @MainActor in
                        self.supportsLiDAR = false
                        self.acceptsDepthReadings = false
                        self.rangefinderStatus = String(localized: "LiDAR 暂不可用，已恢复普通相机")
                    }
                    return
                } catch {
                    self.session.inputs.forEach { self.session.removeInput($0) }
                    self.session.outputs.forEach { self.session.removeOutput($0) }
                    self.videoDeviceInput = nil
                    self.setVideoOutput(nil)
                }
                Task { @MainActor in
                    self.error = .configurationFailed(error.localizedDescription)
                    self.rangefinder.reset()
                    if AVCaptureDevice.default(.builtInLiDARDepthCamera, for: .video, position: .back) != nil {
                        self.rangefinderStatus = String(localized: "LiDAR 测距暂不可用")
                    }
                }
            }
        }
    }

    nonisolated private func checkStartupFrames(token: Int) {
        sessionQueue.asyncAfter(deadline: .now() + 3) { [weak self] in
            guard let self else { return }
            self.frameLock.lock()
            let receivedFrame = self.lastFrameTime != nil
            self.frameLock.unlock()
            let action = self.startupRecovery.timeout(
                token: token, receivedFrame: receivedFrame,
                usingLiDAR: self.videoDeviceInput?.device.deviceType == .builtInLiDARDepthCamera
            )
            switch action {
            case .none: break
            case .retryWithoutDepth:
                self.session.stopRunning()
                self.session.beginConfiguration()
                self.session.outputs.forEach { self.session.removeOutput($0) }
                self.session.inputs.forEach { self.session.removeInput($0) }
                self.videoDeviceInput = nil
                self.setVideoOutput(nil)
                self.depthDataOutput = nil
                self.depthReceiver = nil
                do {
                    try self.addVideoInput(allowLiDAR: false)
                    try self.addVideoDataOutput()
                    self.session.commitConfiguration()
                    self.session.startRunning()
                    Task { @MainActor in
                        self.supportsLiDAR = false
                        self.acceptsDepthReadings = false
                        self.rangefinder.reset()
                        self.rangefinderStatus = String(localized: "LiDAR 暂不可用，已恢复普通相机")
                    }
                    self.checkStartupFrames(token: token)
                } catch {
                    self.session.inputs.forEach { self.session.removeInput($0) }
                    self.session.outputs.forEach { self.session.removeOutput($0) }
                    self.videoDeviceInput = nil
                    self.setVideoOutput(nil)
                    self.session.commitConfiguration()
                    Task { @MainActor in self.error = .configurationFailed(error.localizedDescription) }
                }
            case .showFailure:
                Task { @MainActor in
                    self.rangefinder.reset()
                    self.error = .configurationFailed(String(localized: "相机未输出画面，请关闭占用相机的应用后重试。"))
                }
            }
        }
    }

    /// 添加视频数据输出（用于实时帧捕获）
    nonisolated private func addVideoDataOutput() throws {
        let videoDataOutput = AVCaptureVideoDataOutput()

        // 设置像素格式为32位BGRA，便于处理
        videoDataOutput.videoSettings = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
        ]

        // 设置输出代理
        videoDataOutput.setSampleBufferDelegate(self, queue: videoOutputQueue)

        guard session.canAddOutput(videoDataOutput) else {
            throw CameraError.cannotAddOutput
        }

        session.addOutput(videoDataOutput)
        if let connection = videoDataOutput.connection(with: .video) {
            if #available(iOS 17, *) {
                if connection.isVideoRotationAngleSupported(0) { connection.videoRotationAngle = 0 }
            } else if connection.isVideoOrientationSupported {
                connection.videoOrientation = .landscapeRight
            }
        }
        setVideoOutput(videoDataOutput)
    }

    // Optional attachment. All graph changes and request completion are serialized on sessionQueue.
    nonisolated(unsafe) private var wantsHD = false
    nonisolated(unsafe) private var hdOutput: AVCapturePhotoOutput?
    nonisolated(unsafe) private var hdRevision = 0
    nonisolated(unsafe) private var hdRequest: HDPhotoRequest?

    func setHDEnabled(_ enabled: Bool) {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            self.wantsHD = enabled
            if enabled { self.attachPhotoOutputIfReady() }
            else { self.detachPhotoOutput() }
        }
    }

    nonisolated private func detachPhotoOutput() {
        hdRequest?.finish(nil)
        hdRequest = nil
        guard let output = hdOutput else { return }
        hdOutput = nil
        session.beginConfiguration()
        session.removeOutput(output)
        session.commitConfiguration()
    }

    // Bring up video and depth first. Never switch presets or lenses to satisfy a photo request.
    nonisolated private func attachPhotoOutputIfReady() {
        guard wantsHD, hdOutput == nil, session.isRunning,
              frameLock.withLock({ lastFrameTime != nil }), let device = videoDeviceInput?.device else { return }
        let output = AVCapturePhotoOutput()
        session.beginConfiguration()
        guard session.canAddOutput(output) else { session.commitConfiguration(); return }
        session.addOutput(output)
        let format = device.activeFormat
        let video = CMVideoFormatDescriptionGetDimensions(format.formatDescription)
        func pixels(_ d: CMVideoDimensions) -> Int { Int(d.width) * Int(d.height) }
        let sizes = format.supportedMaxPhotoDimensions.filter { pixels($0) > pixels(video) }
        guard let size = sizes.min(by: { abs(pixels($0) - 12_000_000) < abs(pixels($1) - 12_000_000) }),
              let connection = output.connection(with: .video) else {
            session.removeOutput(output)
            session.commitConfiguration()
            return
        }
        if #available(iOS 17, *) {
            if connection.isVideoRotationAngleSupported(0) { connection.videoRotationAngle = 0 }
        } else if connection.isVideoOrientationSupported {
            connection.videoOrientation = .landscapeRight
        }
        output.maxPhotoDimensions = size
        hdOutput = output
        hdRevision += 1
        let revision = hdRevision
        session.commitConfiguration()
        let configuredAt = ProcessInfo.processInfo.systemUptime
        sessionQueue.asyncAfter(deadline: .now() + 2) { [weak self] in
            guard let self, self.hdRevision == revision, self.hdOutput != nil,
                  self.frameLock.withLock({ (self.lastFrameTime ?? 0) <= configuredAt }) else { return }
            self.detachPhotoOutput()
        }
    }

    func captureHD(for frame: ZoneFrame) async -> (image: CGImage, presentationTime: Double)? {
        guard isRunning, frame.presentationTime != nil, !Task.isCancelled else { return nil }
        let result: HDPhotoRequest.Result? = await withCheckedContinuation { continuation in
            sessionQueue.async { [weak self] in
                guard let self, self.wantsHD, self.hdRequest == nil, self.session.isRunning,
                      let output = self.hdOutput, output.connection(with: .video)?.isActive == true,
                      let device = self.videoDeviceInput?.device, device.uniqueID == frame.reading.cameraID,
                      frame.timing.isCurrent(generation: self.frameLock.withLock({ self.sessionGeneration }),
                                             now: ProcessInfo.processInfo.systemUptime, maxAge: 0.75),
                      device.activeFormat.supportedMaxPhotoDimensions.contains(where: {
                          $0.width == output.maxPhotoDimensions.width && $0.height == output.maxPhotoDimensions.height
                      }) else { continuation.resume(returning: nil); return }
                let request = HDPhotoRequest(queue: self.sessionQueue) { [weak self] result in
                    self?.hdRequest = nil
                    continuation.resume(returning: result)
                }
                self.hdRequest = request
                let settings = AVCapturePhotoSettings()
                settings.maxPhotoDimensions = output.maxPhotoDimensions
                settings.photoQualityPrioritization = output.maxPhotoQualityPrioritization
                output.capturePhoto(with: settings, delegate: request)
                self.sessionQueue.asyncAfter(deadline: .now() + 5) { request.finish(nil) }
            }
        }
        guard !Task.isCancelled, isRunning,
              frameLock.withLock({ sessionGeneration == frame.sessionGeneration }) else { return nil }
        return result
    }

    // MARK: - Public Metering Methods

    /// Optional output: failure must leave ordinary camera metering available.
    nonisolated private func addDepthDataOutputIfSupported() {
        guard videoDeviceInput?.device.deviceType == .builtInLiDARDepthCamera,
              videoDeviceInput?.device.activeDepthDataFormat != nil else {
            Task { @MainActor in self.rangefinderStatus = String(localized: "此设备不支持 LiDAR 测距") }
            return
        }
        let output = AVCaptureDepthDataOutput()
        guard session.canAddOutput(output) else {
            Task { @MainActor in self.rangefinderStatus = String(localized: "LiDAR 测距暂不可用") }
            return
        }
        // Avoid filling holes with inferred depth at subject boundaries.
        output.isFilteringEnabled = false
        output.alwaysDiscardsLateDepthData = true
        let receiver = LiDARDepthReceiver { [weak self] distance, capturedAt in
            Task { @MainActor [weak self] in
                guard let self, self.acceptsDepthReadings,
                      capturedAt >= self.depthAcceptAfter,
                      ProcessInfo.processInfo.systemUptime - capturedAt < 0.5 else { return }
                self.rangefinder.update(distance, at: capturedAt)
            }
        }
        output.setDelegate(receiver, callbackQueue: videoOutputQueue)
        session.addOutput(output)
        depthReceiver = receiver
        depthDataOutput = output
        Task { @MainActor in
            self.supportsLiDAR = true
            self.rangefinderStatus = String(localized: "对准主体测距")
        }
    }

    func cancelMetering() {
        measurementGeneration += 1
        frameLock.withLock {
            spotRequest = nil
            spotSample = nil
        }
        isMetering = false
        meteringMessage = nil
    }

    // Take the next composition frame without moving AE or adding another sample to the average.
    func captureComposition() async -> (frame: ZoneFrame, image: CGImage)? {
        guard !isMetering else { return nil }
        guard isRunning, hasVideoFrames, let crop = viewToSensor() else {
            meteringMessage = String(localized: "相机尚未就绪，请稍后重试。")
            return nil
        }
        isMetering = true
        meteringMessage = nil
        measurementGeneration += 1
        let generation = measurementGeneration
        let sessionID = frameLock.withLock {
            spotSample = nil
            spotRequest = generation
            return sessionGeneration
        }
        defer {
            frameLock.withLock {
                if spotRequest == generation {
                    spotRequest = nil
                    spotSample = nil
                }
            }
            if measurementGeneration == generation { isMetering = false }
        }
        for _ in 0..<50 {
            do { try await Task.sleep(nanoseconds: 10_000_000) } catch { return nil }
            guard generation == measurementGeneration else { return nil }
            guard isRunning, crop == viewToSensor(),
                  frameLock.withLock({ sessionID == sessionGeneration }) else { break }
            guard let sample = frameLock.withLock({ spotSample }),
                  sample.timing.isCurrent(generation: sessionID, now: ProcessInfo.processInfo.systemUptime, maxAge: 0.3)
            else { continue }
            let exposure = sample.exposure
            guard let raw = ExposureCalculator.ev100(aperture: exposure.aperture, duration: exposure.duration,
                                                      iso: exposure.iso) else { continue }
            let reading = ZoneMeteringReading(cells: [], rawEV100: raw,
                ev100: raw + Self.calibration(for: exposure.cameraID), cameraID: exposure.cameraID,
                isStable: !exposure.isAdjusting, time: sample.timing.deliveredAt)
            let frame = ZoneFrame(reading: reading, buffer: sample.buffer, viewToSensor: crop, timing: sample.timing)
            if let image = frame.snapshot() { return (frame, image) }
        }
        meteringMessage = String(localized: "未能定格构图，测光点已保留，请重试。")
        return nil
    }

    func meter(at point: CGPoint) async -> CameraMeteringReading? {
        await meteredFrame(at: point)?.reading
    }

    func meterWithFrame(at point: CGPoint) async -> (reading: CameraMeteringReading, frame: ZoneFrame, image: CGImage)? {
        guard let result = await meteredFrame(at: point), !Task.isCancelled else { return nil }
        guard isRunning, viewToSensor() == result.frame.viewToSensor,
              result.frame.timing.isCurrent(generation: frameLock.withLock { sessionGeneration },
                                            now: ProcessInfo.processInfo.systemUptime, maxAge: 0.3),
              let image = result.frame.snapshot() else {
            meteringMessage = String(localized: "无法定格测光画面，请重试。")
            return nil
        }
        return (result.reading, result.frame, image)
    }

    private func meteredFrame(at normalizedPreviewPoint: CGPoint) async -> (reading: CameraMeteringReading, frame: ZoneFrame)? {
        guard !isMetering else { return nil }
        guard isRunning, hasVideoFrames, let layer = registeredPreviewLayer, let crop = viewToSensor(),
              layer.bounds.width > 0, layer.bounds.height > 0 else {
            meteringMessage = String(localized: "相机尚未就绪，请稍后再测光。")
            return nil
        }
        let devicePoint = normalizedPreviewPoint.applying(crop)
        guard (0...1).contains(devicePoint.x), (0...1).contains(devicePoint.y) else {
            meteringMessage = String(localized: "测光位置不在取景范围内。")
            return nil
        }
        isMetering = true
        meteringMessage = nil
        measurementGeneration += 1
        let generation = measurementGeneration
        let sessionID = frameLock.withLock { sessionGeneration }
        defer {
            frameLock.withLock {
                if spotRequest == generation {
                    spotRequest = nil
                    spotSample = nil
                }
            }
            if measurementGeneration == generation { isMetering = false }
        }
        do {
            let cameraID: String = try await withCheckedThrowingContinuation { continuation in
                sessionQueue.async { [weak self] in
                    guard let self, let device = self.videoDeviceInput?.device, self.session.isRunning else {
                        continuation.resume(throwing: CameraError.deviceNotFound)
                        return
                    }
                    do {
                        guard device.isExposurePointOfInterestSupported,
                              device.isExposureModeSupported(.continuousAutoExposure) else {
                            throw CameraError.configurationFailed(String(localized: "此相机不支持位置测光。"))
                        }
                        try device.lockForConfiguration()
                        device.exposurePointOfInterest = devicePoint
                        device.setExposureTargetBias(0, completionHandler: nil)
                        device.exposureMode = .continuousAutoExposure
                        device.unlockForConfiguration()
                        continuation.resume(returning: device.uniqueID)
                    } catch { continuation.resume(throwing: error) }
                }
            }
            // The device may briefly report its previous stable state after changing the ROI.
            try await Task.sleep(nanoseconds: 300_000_000)
            guard generation == measurementGeneration, !Task.isCancelled else { return nil }
            frameLock.withLock { spotRequest = generation }
            var convergence = ExposureConvergence()
            for _ in 0..<60 {
                try Task.checkCancellation()
                guard generation == measurementGeneration, isRunning else { return nil }
                guard registeredPreviewLayer === layer, viewToSensor() == crop,
                      frameLock.withLock({ sessionGeneration == sessionID }) else {
                    meteringMessage = String(localized: "取景范围已变化，请重新测光。")
                    return nil
                }
                guard let sample = frameLock.withLock({ spotSample }),
                      sample.exposure.cameraID == cameraID,
                      sample.timing.isCurrent(generation: sessionID, now: ProcessInfo.processInfo.systemUptime, maxAge: 0.3)
                else {
                    // A gap in delivery invalidates all previous evidence of AE convergence.
                    convergence = ExposureConvergence()
                    try await Task.sleep(nanoseconds: 40_000_000)
                    continue
                }
                if let raw = convergence.append(sample.exposure) {
                    let calibrated = raw + Self.calibration(for: cameraID)
                    let reading = CameraMeteringReading(rawEV100: raw, ev100: calibrated,
                        cameraID: cameraID, spreadEV: convergence.spread, capturedAt: sample.timing.capturedAt)
                    // Convergence averages four stable samples. The last one supplies the image.
                    let spot = ZoneMeteringReading(cells: [], rawEV100: raw, ev100: calibrated,
                        cameraID: cameraID, isStable: true, time: sample.timing.deliveredAt)
                    return (reading, ZoneFrame(reading: spot, buffer: sample.buffer,
                                               viewToSensor: crop, timing: sample.timing))
                }
                try await Task.sleep(nanoseconds: 40_000_000)
            }
            guard generation == measurementGeneration else { return nil }
            meteringMessage = String(localized: "光线尚未稳定或超出相机测光范围，请对准主体后重试。")
        } catch is CancellationError {
            return nil
        } catch {
            if generation == measurementGeneration { meteringMessage = error.localizedDescription }
        }
        return nil
    }

    nonisolated private static func calibration(for cameraID: String) -> Double {
        let offset = UserDefaults.standard.double(forKey: "metering.calibration.\(cameraID)")
        return offset.isFinite && abs(offset) <= 5 ? offset : 0
    }

    /// Calibration is per capture device, and separate from artistic exposure compensation.
    func calibrate(rawEV100: Double, referenceEV100: Double, cameraID: String) -> Double? {
        guard let offset = ExposureCalculator.calibrationOffset(rawEV100: rawEV100, referenceEV100: referenceEV100) else { return nil }
        UserDefaults.standard.set(offset, forKey: "metering.calibration.\(cameraID)")
        return offset
    }

    /// 添加视频输入
    nonisolated private func addVideoInput(allowLiDAR: Bool = true, physical: AVCaptureDevice? = nil, request: FinderRequest? = nil) throws {
        // 获取后置摄像头
        let lidar = allowLiDAR ? AVCaptureDevice.default(.builtInLiDARDepthCamera, for: .video, position: .back) : nil
        let depthVideoFormat = lidar?.formats.last {
            let dimensions = CMVideoFormatDescriptionGetDimensions($0.formatDescription)
            return dimensions.width <= 1920 && !($0.supportedDepthDataFormats.isEmpty)
                && !$0.isVideoBinned
                && $0.videoSupportedFrameRateRanges.contains { $0.minFrameRate <= 30 && $0.maxFrameRate >= 30 }
                && $0.supportedDepthDataFormats.contains {
                    CMFormatDescriptionGetMediaSubType($0.formatDescription) == kCVPixelFormatType_DepthFloat16
                        && $0.videoSupportedFrameRateRanges.contains { $0.minFrameRate <= 30 && $0.maxFrameRate >= 30 }
                }
                && CMFormatDescriptionGetMediaSubType($0.formatDescription) == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
        }
        guard let videoDevice = physical ?? (depthVideoFormat == nil ? nil : lidar)
                ?? AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) else {
            throw CameraError.deviceNotFound
        }

        // Attach the input BEFORE setting formats: adding an input can select a new format.
        let videoInput = try AVCaptureDeviceInput(device: videoDevice)
        guard session.canAddInput(videoInput) else { throw CameraError.cannotAddInput }
        session.addInput(videoInput)
        videoDeviceInput = videoInput
        session.sessionPreset = .high

        // 配置设备以获得更好曝光控制
        try videoDevice.lockForConfiguration()
        defer { videoDevice.unlockForConfiguration() }

        if videoDevice.deviceType == .builtInLiDARDepthCamera, let format = depthVideoFormat {
            // Setting activeFormat on the attached device selects inputPriority automatically.
            // Do not mutate the session preset while holding the device configuration lock.
            videoDevice.activeFormat = format
            videoDevice.activeDepthDataFormat = format.supportedDepthDataFormats.last {
                CMFormatDescriptionGetMediaSubType($0.formatDescription) == kCVPixelFormatType_DepthFloat16
                    && $0.videoSupportedFrameRateRanges.contains { $0.minFrameRate <= 30 && $0.maxFrameRate >= 30 }
            }
            videoDevice.activeVideoMinFrameDuration = CMTime(value: 1, timescale: 30)
            videoDevice.activeVideoMaxFrameDuration = CMTime(value: 1, timescale: 30)
        }
        let lens = Self.describe(videoDevice)
        let target = request.map { lens.zoom(gate: $0.gate, mm: $0.mm) } ?? 1
        let zoom = min(videoDevice.maxAvailableVideoZoomFactor, max(videoDevice.minAvailableVideoZoomFactor, target))
        videoDevice.videoZoomFactor = zoom
        if let request {
            let status = target < zoom ? String(localized: "视角不足 · 试更长焦距") :
                target > zoom ? String(localized: "变焦不足 · 试更短焦距") : lens.name + String(format: " %.2f×", locale: .current, zoom)
            Task { @MainActor in
                guard self.finder == request else { return }
                self.finderZoom = zoom
                self.finderStatus = status
            }
        }

        // 设置曝光模式为自动（支持连续自动曝光）
        if videoDevice.isExposureModeSupported(.continuousAutoExposure) {
            videoDevice.exposureMode = .continuousAutoExposure
        }

        // 设置对焦模式
        if videoDevice.isFocusModeSupported(.continuousAutoFocus) {
            videoDevice.focusMode = .continuousAutoFocus
        }

        // 设置白平衡
        if videoDevice.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) {
            videoDevice.whiteBalanceMode = .continuousAutoWhiteBalance
        }

    }
}

// MARK: - AVCaptureVideoDataOutputSampleBufferDelegate

extension CameraManager: AVCaptureVideoDataOutputSampleBufferDelegate {

    nonisolated func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let now = ProcessInfo.processInfo.systemUptime
        frameLock.lock()
        guard videoDataOutput === output else {
            frameLock.unlock()
            return
        }
        let film = simulationBusy ? nil : simulation
        let filmCrop = simulationCrop
        let filmGeneration = simulationGeneration
        if film != nil { simulationBusy = true }
        let request = spotRequest
        let sessionID = sessionGeneration
        let isFirstFrame = lastFrameTime == nil
        lastFrameTime = now
        let shouldAnalyze = !assistBusy && now >= nextAssistTime && (assist != nil || zonesEnabled)
        let settings = assist
        let transform = zoneTransform
        let divisions = zoneDivisions
        let generation = assistGeneration
        if shouldAnalyze {
            assistBusy = true
            nextAssistTime = now + 0.1
        }
        frameLock.unlock()
        #if DEBUG
        metrics.frame(at: now, generation: sessionID) {
            guard let camera = (connection.inputPorts.first?.input as? AVCaptureDeviceInput)?.device else { return .init() }
            let lens = Self.describe(camera)
            return .init(width: CVPixelBufferGetWidth(buffer), height: CVPixelBufferGetHeight(buffer),
                         lens: camera.deviceType == .builtInLiDARDepthCamera ? String(localized: "广角 + LiDAR") : lens.name,
                         fov: lens.horizontalFOV, zoom: camera.videoZoomFactor)
        }
        #endif
        guard film != nil || request != nil || shouldAnalyze || isFirstFrame else { return }
        let timing = FrameTiming(presentationTime: CMSampleBufferGetPresentationTimeStamp(sampleBuffer).seconds,
                                 deliveredAt: now, sessionGeneration: sessionID)
        let device = request != nil || (shouldAnalyze && transform != nil)
            ? (connection.inputPorts.first?.input as? AVCaptureDeviceInput)?.device : nil
        if let request, let device {
            // AVCaptureDevice reports delivery-time metadata, not per-frame photo EXIF.
            let exposure = CameraExposureSnapshot(aperture: Double(device.lensAperture),
                duration: CMTimeGetSeconds(device.exposureDuration), iso: Double(device.iso),
                targetOffset: Double(device.exposureTargetOffset), targetBias: Double(device.exposureTargetBias),
                isAdjusting: device.isAdjustingExposure, hasFreshFrame: true, cameraID: device.uniqueID,
                frameTime: timing.presentationTime ?? now)
            frameLock.withLock {
                if spotRequest == request, sessionID == sessionGeneration {
                    spotSample = SpotSample(buffer: buffer, exposure: exposure, timing: timing)
                }
            }
        }
        // Keep at most one buffer in flight so analysis never queues behind camera frames.
        if shouldAnalyze {
            // Read exposure from this output's camera at delivery, before hopping queues.
            let ev = device.flatMap {
                ExposureCalculator.ev100(aperture: Double($0.lensAperture),
                                         duration: CMTimeGetSeconds($0.exposureDuration), iso: Double($0.iso))
            }
            let stable = device.map { !$0.isAdjustingExposure && abs($0.exposureTargetOffset) <= 0.2 } ?? false
            let cameraID = device?.uniqueID
            assistQueue.async(execute: DispatchWorkItem { [weak self] in
                var reading: ZoneFrame?
                if let transform, let ev, let cameraID {
                    reading = ZoneMeteringReading.measure(buffer, viewToSensor: transform,
                        cameraEV: ev, calibration: Self.calibration(for: cameraID),
                        cameraID: cameraID, isStable: stable, time: now, divisions: divisions).map { ZoneFrame(reading: $0, buffer: buffer, viewToSensor: transform, timing: timing) }
                }
                let image = settings?.render(buffer)
                Task { @MainActor [weak self, reading] in
                    self?.displayAssist(image, zones: reading, generation: generation, time: now)
                }
            })
        }
        if let film {
            simulationQueue.async(execute: DispatchWorkItem { [weak self] in
                #if DEBUG
                let started = ProcessInfo.processInfo.systemUptime
                #endif
                let image: CGImage? = autoreleasepool {
                    var source: CGImage?
                    guard VTCreateCGImageFromCVPixelBuffer(buffer, options: nil, imageOut: &source) == noErr,
                          let source else { return nil }
                    return FilmRenderer.render(source, key: film.key, compensation: film.compensation,
                                               effects: film.effects.framed(source, crop: filmCrop))
                }
                Task { @MainActor [weak self] in
                    #if DEBUG
                    if image != nil {
                        let now = ProcessInfo.processInfo.systemUptime
                        self?.metrics.rendered(at: now, generation: sessionID, ms: (now - started) * 1000)
                    }
                    #endif
                    self?.displaySimulation(image, settings: film, generation: filmGeneration, timing: timing)
                }
            })
        }
        if isFirstFrame {
            sessionQueue.async { [weak self] in self?.attachPhotoOutputIfReady() }
            #if DEBUG
            print("[LightMeter camera] first video frame")
            #endif
            Task { @MainActor [weak self] in
                guard let self, self.startupRequestedAt != nil else { return }
                self.hasVideoFrames = true
            }
        }
    }
}

// AVCapturePhotoOutput delivers processing and terminal callbacks in order. Only the session
// queue consumes the completion so cancellation, timeout and late callbacks cannot resume twice.
private final class HDPhotoRequest: NSObject, AVCapturePhotoCaptureDelegate, @unchecked Sendable {
    typealias Result = (image: CGImage, presentationTime: Double)
    private let queue: DispatchQueue
    private var completion: ((Result?) -> Void)?
    private var processed: Result?

    init(queue: DispatchQueue, completion: @escaping (Result?) -> Void) {
        self.queue = queue
        self.completion = completion
    }

    func finish(_ result: Result?) {
        dispatchPrecondition(condition: .onQueue(queue))
        let callback = completion
        completion = nil
        callback?(result)
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto,
                     error: Error?) {
        let timestamp = photo.timestamp.seconds
        guard error == nil, timestamp.isFinite, let data = photo.fileDataRepresentation(),
              let source = CGImageSourceCreateWithData(data as CFData, nil) else { return }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: false,
            kCGImageSourceThumbnailMaxPixelSize: 4096,
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              image.width >= image.height else { return }
        processed = (image, timestamp)
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishCaptureFor resolvedSettings: AVCaptureResolvedPhotoSettings,
                     error: Error?) {
        let result = error == nil ? processed : nil
        processed = nil
        queue.async { self.finish(result) }
    }
}

// MARK: - Camera Error

enum CameraError: LocalizedError {
    case permissionDenied
    case deviceNotFound
    case cannotAddInput
    case cannotAddOutput
    case configurationFailed(String)

    var errorDescription: String? {
        switch self {
        case .permissionDenied:
            return String(localized: "相机权限被拒绝。请在设置中允许访问相机。")
        case .deviceNotFound:
            return String(localized: "无法找到相机设备。")
        case .cannotAddInput:
            return String(localized: "无法添加相机输入。")
        case .cannotAddOutput:
            return String(localized: "无法添加视频输出。")
        case .configurationFailed(let message):
            return String(localized: "相机配置失败: \(message)")
        }
    }
}
