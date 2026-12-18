import SwiftUI
import Combine

// MARK: - Main Metering View

/// 主测光界面视图
/// 整合所有组件的完整测光界面
struct MainMeteringView: View {

    // MARK: - View Model

    @StateObject private var viewModel = MeteringViewModel(defaults: .standard)

    // MARK: - Camera Manager

    @StateObject private var cameraManager = CameraManager()
    @Environment(\.scenePhase) private var scenePhase
    private let distanceClock = Timer.publish(every: 0.25, on: .main, in: .common).autoconnect()

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum Control { case film, aperture, shutter }
    @State private var expandedControl: Control?

    private typealias Still = (frame: ZoneFrame, image: CGImage)
    @State private var zoneStill: Still?
    @State private var spotStill: Still?
    @State private var savedIDs: [ViewfinderMode: UUID] = [:]
    @StateObject private var history = ReadingHistory()
    @State private var showHistory = false
    @AppStorage("meter.savePhoto") private var savePhoto = true
    private var frozen: Still? {
        switch viewModel.mode {
        case .spot: return spotStill
        case .zones: return zoneStill
        default: return nil
        }
    }
    @State private var assistMode: PreviewAssist.Mode = .off
    @State private var showBulb = false
    @State private var showSettings = false
    @AppStorage("lens.mm") private var focalLength = 50
    @AppStorage("lens.circle") private var circle = 0.03

    var body: some View {
        VStack(spacing: 0) {
            TopToolbar(currentFilm: viewModel.selectedFilm,
                       calibration: viewModel.filmCalibration,
                       effectiveISO: viewModel.effectiveISO,
                       currentEV: viewModel.selectedPoint?.ev ?? viewModel.currentExposure.ev,
                       lockedDistance: cameraManager.rangefinder.isLocked ? cameraManager.rangefinder.meters : nil,
                       isExpanded: expandedControl == .film) {
                toggle(.film)
            }
            .opacity(isMeteringMode ? 1 : 0)
            .allowsHitTesting(isMeteringMode)
            .accessibilityHidden(!isMeteringMode)
            .overlay {
                if !isMeteringMode { Label("激光测距", systemImage: "ruler").font(.headline) }
            }

            CameraPreviewView(
                session: cameraManager.session,
                meteringPoints: viewModel.meteringPoints,
                selectedPointId: viewModel.selectedPointId,
                onTap: { location in
                    measure(at: location)
                },
                onPointTap: { point in
                    expandedControl = nil
                    viewModel.selectPoint(id: point.id)
                },
                mode: viewModel.mode,
                isDistanceLocked: cameraManager.rangefinder.isLocked,
                cameraError: cameraManager.error?.localizedDescription,
                onRetryCamera: {
                    cameraManager.stopSession()
                    Task {
                        await cameraManager.requestPermission()
                        if scenePhase != .background { cameraManager.startSession() }
                    }
                },
                isSessionRunning: cameraManager.isRunning,
                previewRevision: cameraManager.previewRevision,
                onPreviewStateChange: { cameraManager.previewDidChange($0) },
                onPreviewLayerAvailable: { cameraManager.registerPreviewLayer($0) },
                isMetering: isMeteringMode && cameraManager.isMetering,
                meteringMessage: isMeteringMode ? cameraManager.meteringMessage : nil,
                previewCompensation: viewModel.previewCompensation,
                assistDisplay: cameraManager.assistDisplay,
                frozen: showingFrozen ? frozen : nil, assistMode: assistMode
            )
            .frame(maxHeight: .infinity)
            .overlay {
                if viewModel.mode == .zones {
                    ZoneMeteringOverlay(viewModel: viewModel, reading: cameraManager.zoneReading)
                        .allowsHitTesting(false)
                }
            }
            .onAppear { updateAssist() }
            .onChange(of: needsZoneReading) { _ in updateZoneSampling() }
            .onChange(of: viewModel.zoneDivisions) { _ in updateZoneSampling() }
            .onAppear { updateZoneSampling() }
            .onChange(of: assistMode) { _ in updateAssist() }
            .onChange(of: viewModel.previewCompensation) { _ in updateAssist() }
            .onChange(of: showingFrozen) { _ in updateAssist() }
            .onChange(of: isMeteringMode) { _ in updateAssist() }
            .overlay(alignment: .topLeading) {
                if isMeteringMode && expandedControl != .film && !cameraManager.isMetering && cameraManager.meteringMessage == nil {
                    assistButton.padding(12)
                }
            }
            .overlay(alignment: .top) {
                if isMeteringMode && expandedControl == .film {
                    FilmSelectorView(selectedFilm: viewModel.selectedFilm) { film in
                        if film != viewModel.selectedFilm {
                            viewModel.selectFilm(film)
                        }
                        expandedControl = nil
                    }
                    .padding(.top, 6)
                    .background(.black)
                }
            }
            .overlay(alignment: .bottomLeading) {
                if isMeteringMode {
                    HStack(spacing: 2) {
                        Button { showSettings = true } label: {
                            Image(systemName: "slider.horizontal.3").frame(width: 44, height: 44)
                        }
                        .accessibilityLabel("胶卷与器材")
                        if needsZoneReading {
                            Button(action: viewModel.cycleZoneDensity) {
                                Text("\(viewModel.zoneCount) 区")
                                    .font(.footnote.monospacedDigit().bold())
                                    .frame(minWidth: 52, minHeight: 44)
                            }
                            .accessibilityLabel("切换分区数量")
                            .accessibilityValue("\(viewModel.zoneCount) 区")
                        }
                        if !viewModel.meteringPoints.isEmpty {
                            Button { showBulb = true } label: {
                                Image(systemName: "timer").frame(width: 44, height: 44)
                            }
                            .disabled(cameraManager.isMetering || history.saving)
                            .accessibilityLabel("ND 与长曝光")
                            Button {
                                clearScene()
                            } label: {
                                Image(systemName: "arrow.counterclockwise").frame(width: 44, height: 44)
                            }
                            .accessibilityLabel("清空本张测光和测距")
                        }
                    }
                    .buttonStyle(.plain)
                    .background(.black.opacity(0.74), in: Capsule())
                    .padding(12)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if isMeteringMode {
                    HStack(spacing: 0) {
                        methodButton(.spot, label: "单点测光", symbol: "circle.fill")
                        methodButton(.metering, label: "多点测光", symbol: "circle.grid.2x2.fill")
                        methodButton(.zones, label: "分区测光", symbol: "square.grid.3x3.fill")
                    }
                    .padding(2)
                    .background(.black.opacity(0.74), in: Capsule())
                    .padding(12)
                }
            }
            .task {
                await cameraManager.requestPermission()
                guard !Task.isCancelled else { return }
                // Initial appearance and permission sheets may still report .inactive.
                if scenePhase != .background { cameraManager.startSession() }
            }
            .onDisappear {
                // 停止相机会话
                cameraManager.stopSession()
            }

            Picker("取景模式", selection: $viewModel.showRangefinder) {
                Text("测光").tag(false)
                Text("测距").tag(true)
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 290)
            .padding(.vertical, 6)
            .onChange(of: viewModel.mode) { _ in
                expandedControl = nil
                cameraManager.cancelMetering()
            }

            if isMeteringMode {
                meteringControls
            } else {
                meteringControls.hidden().overlay {
                    VStack(spacing: 12) {
                        DistanceControls(reading: cameraManager.rangefinder,
                                     status: cameraManager.hasPermission ? cameraManager.rangefinderStatus : "需要相机权限",
                                     isSupported: cameraManager.supportsLiDAR,
                                     onToggleLock: cameraManager.toggleDistanceLock)
                        depthReadout
                    }
                }
            }
        }
        .background(MeterStyle.body.ignoresSafeArea())
        .tint(MeterStyle.amber)
        .task { await history.load() }
        .sheet(isPresented: $showHistory) {
            NavigationStack {
                ReadingHistoryView(history: history)
                    .toolbar { Button("完成") { showHistory = false } }
            }
        }
        .alert("测光记录", isPresented: Binding(
            get: { history.errorMessage != nil },
            set: { if !$0 { history.errorMessage = nil } })) {
                Button("重试") { history.retry() }
                Button("取消", role: .cancel) { history.discardFailure() }
            } message: { Text(history.errorMessage ?? "") }
        .sheet(isPresented: $showBulb) {
            let point = viewModel.selectedPoint?.exposureParams
            LongExposureView(film: viewModel.selectedFilm,
                             aperture: point?.aperture ?? viewModel.currentExposure.aperture,
                             base: point?.shutterSpeed ?? viewModel.currentExposure.shutterSpeed) { exposure in
                saveReading(bulb: exposure)
                clearScene()
                showBulb = false
            }
        }
        .sheet(isPresented: $showSettings) { settings }
        .onReceive(distanceClock) { _ in cameraManager.expireDistance() }
        .onChange(of: scenePhase) { phase in
            if phase == .active {
                Task {
                    await cameraManager.requestPermission()
                    if scenePhase != .background { cameraManager.startSession() }
                }
            } else if phase == .background {
                cameraManager.stopSession()
            }
        }
    }

    private var showingFrozen: Bool {
        frozen != nil && !viewModel.meteringPoints.isEmpty
    }

    private func updateAssist() {
        cameraManager.configureAssist(mode: isMeteringMode && !showingFrozen ? assistMode : .off,
                                      compensation: viewModel.previewCompensation)
    }

    private var assistButton: some View {
        Button {
            switch assistMode {
            case .off: assistMode = .warnings
            case .warnings: assistMode = .falseColor
            case .falseColor: assistMode = .off
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "circle.lefthalf.filled")
                    .foregroundStyle(assistMode == .off ? Color.white : .yellow)
                switch assistMode {
                case .off: Text("曝光辅助")
                case .warnings: Text("蓝 ≤5% · 斜纹 ≥95%")
                case .falseColor:
                    Text("暗")
                    HStack(spacing: 1) {
                        ForEach(PreviewAssist.palette, id: \.self) { rgba in
                            Color(red: Double(rgba >> 24) / 255,
                                  green: Double((rgba >> 16) & 255) / 255,
                                  blue: Double((rgba >> 8) & 255) / 255)
                                .frame(width: 9, height: 12)
                        }
                    }
                    Text("亮")
                }
            }
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background(.black.opacity(0.74), in: Capsule())
            .frame(minHeight: 44, alignment: .top)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("曝光辅助")
        .accessibilityValue(assistMode.rawValue)
        .accessibilityHint("依次切换明暗警示、假色分区和关闭")
    }

    private var isMeteringMode: Bool { !viewModel.showRangefinder }

    private func methodButton(_ method: ViewfinderMode, label: String, symbol: String) -> some View {
        let selected = viewModel.mode == method
        return Button {
            viewModel.mode = method
        } label: {
            ZStack {
                RoundedRectangle(cornerRadius: 3)
                    .strokeBorder(lineWidth: 1.5)
                    .frame(width: 24, height: 18)
                Image(systemName: symbol)
                    .font(.system(size: method == .spot ? 6 : 11, weight: .medium))
            }
            .foregroundStyle(selected ? Color.yellow : .white)
            .frame(width: 44, height: 44)
            .background(.white.opacity(selected ? 0.15 : 0), in: Capsule())
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var meteringControls: some View {
        VStack(spacing: 0) {
            Group {
                if history.saving {
                    Text("正在保存到本机…")
                } else if let warning = viewModel.exposureWarning {
                    Label(warning, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                } else if viewModel.activeMethod == .zones {
                    if !viewModel.meteringPoints.isEmpty {
                        Text("\(viewModel.zoneCount) 区读数已锁定 · 数字为相对中灰的 EV")
                    } else if cameraManager.zoneReading?.isStable == true {
                        Text("\(viewModel.zoneCount) 区估算 · " + (savePhoto ? "锁定并保存原色照片" : "仅锁定读数与画面"))
                    } else {
                        Text("等待曝光稳定 · 请保持取景")
                    }
                } else if viewModel.meteringPoints.isEmpty {
                    Text(viewModel.activeMethod == .spot
                         ? (savePhoto ? "中央测光并拍照 · 原色预览" : "仅测光 · 瞄准中央方框") : "轻点画面添加测光点")
                } else if spotStill != nil && viewModel.mode == .spot {
                    Text("已定格 · 点击中央键继续取景")
                } else if let low = viewModel.meteringPoints.map(\.ev).min(),
                          let high = viewModel.meteringPoints.map(\.ev).max(), high > low {
                    Text(String(format: "亮度跨度 %.1f EV", high - low))
                } else {
                    Text("滑动分区尺补偿 · 双击归零")
                }
            }
            .font(.caption).foregroundStyle(.secondary).frame(height: 18)
            ZStack {
                if expandedControl == .aperture {
                    ExposureDial(values: viewModel.apertures, selection: viewModel.lockedAperture,
                                 format: ExposureCalculator.formatAperture) { value in
                        if let value { viewModel.lockAperture(value) }
                        else { viewModel.unlockAperture() }
                    }
                } else if expandedControl == .shutter {
                    ExposureDial(values: viewModel.shutters, selection: viewModel.lockedShutter,
                                 format: ExposureCalculator.formatShutterSpeed) { value in
                        if let value { viewModel.lockShutter(value) }
                        else { viewModel.unlockShutter() }
                    }
                } else {
                    ZoneScaleView(
                        minZone: viewModel.filmCalibration.minZone,
                        maxZone: viewModel.filmCalibration.maxZone,
                        meteringPoints: viewModel.meteringPoints,
                        onShutterOffsetChange: { offset in
                            viewModel.updateShutterDragOffset(offset)
                        },
                        onShutterOffsetEnd: { offset in
                            viewModel.endShutterDragWithOffset(offset)
                        },
                        onReset: viewModel.resetShutterOffset
                    )
                    .padding(.horizontal, 16)
                    .transition(.opacity)
                }
            }
            .frame(minHeight: 80)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: expandedControl)
            ExposureInfoView(viewModel: viewModel, onApertureTap: { toggle(.aperture) },
                             onShutterTap: { toggle(.shutter) })
            actionBar
                .frame(height: 68)
                .padding(.horizontal, 18)
        }
    }

    @ViewBuilder private var actionBar: some View {
        if let point = viewModel.selectedPoint {
            PointEditMenuView(viewModel: viewModel, point: point, cameraManager: cameraManager)
                .font(.footnote).id(point.id)
        } else {
            ZStack {
                HStack {
                    Button {
                        if viewModel.mode == .metering && !viewModel.meteringPoints.isEmpty {
                            saveReading()
                            clearScene()
                        } else {
                            showHistory = true
                        }
                    } label: {
                        VStack(spacing: 2) {
                            Image(systemName: "photo.stack")
                            Text(viewModel.mode == .metering && !viewModel.meteringPoints.isEmpty
                                 ? "保存参数" : "测光记录").font(.caption)
                        }
                        .frame(minWidth: 60, minHeight: 44)
                    }
                    .disabled(history.saving || cameraManager.isMetering)
                    Spacer()
                    Button(action: viewModel.resetShutterOffset) {
                        Text(String(format: "%+.1f EV", viewModel.previewCompensation))
                            .font(.subheadline.monospacedDigit()).frame(minHeight: 44)
                    }
                    .accessibilityLabel("曝光补偿归零")
                }
                if viewModel.activeMethod == .spot {
                    Button {
                        if spotStill != nil {
                            spotStill = nil
                            savedIDs[.spot] = nil
                            viewModel.meteringPoints.removeAll()
                            viewModel.resetToAutoExposure()
                        } else {
                            measure(at: CGPoint(x: 0.5, y: 0.5))
                        }
                    } label: {
                        Circle().fill(cameraManager.isMetering || spotStill != nil ? MeterStyle.amber : MeterStyle.paper)
                            .padding(5).overlay(Circle().strokeBorder(.white, lineWidth: 2))
                            .frame(width: 60, height: 60)
                    }
                    .overlay {
                        if spotStill != nil {
                            Image(systemName: "play.fill").foregroundStyle(.black).allowsHitTesting(false)
                        }
                    }
                    .accessibilityLabel(spotStill != nil ? "继续取景" : savePhoto ? "测光并拍照" : "中央测光")
                    .disabled((!cameraManager.isRunning && spotStill == nil) || cameraManager.isMetering || history.saving)
                } else if viewModel.activeMethod == .zones {
                    zoneActions
                } else {
                    Menu {
                        Picker("曝光策略", selection: $viewModel.strategy) {
                            ForEach(ExposureStrategy.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                        }
                    } label: {
                        Text("\(viewModel.strategy.rawValue) · \(viewModel.meteringPoints.count) 点 ⌄")
                            .font(.subheadline).frame(minHeight: 44)
                    }
                }
            }
            .buttonStyle(.plain)
        }
    }

    private func updateZoneSampling() {
        cameraManager.setZoneMeteringEnabled(needsZoneReading, divisions: viewModel.zoneDivisions)
    }

    private var needsZoneReading: Bool {
        viewModel.mode == .zones && viewModel.meteringPoints.isEmpty
    }

    private var zoneActions: some View {
        HStack(spacing: 4) {
            Button {
                if needsZoneReading {
                    guard let capture = cameraManager.captureZones() else { return }
                    viewModel.lockZones(capture.frame.reading)
                    guard !viewModel.meteringPoints.isEmpty else { return }
                    zoneStill = capture
                    if savePhoto { saveReading(still: capture) }
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                } else {
                    zoneStill = nil
                    savedIDs[.zones] = nil
                    viewModel.unlockZones()
                }
            } label: {
                Image(systemName: needsZoneReading ? "lock.open" : "lock.fill")
                    .foregroundStyle(needsZoneReading ? Color.white : .yellow)
                    .frame(width: 44, height: 44)
                    .background(.white.opacity(0.12), in: Circle())
            }
            .accessibilityLabel(needsZoneReading ? "锁定分区读数" : "恢复实时分区测光")
            .disabled(history.saving || (needsZoneReading && cameraManager.zoneReading?.isStable != true))
            Button {
                let strategies = ExposureStrategy.allCases
                let next = (strategies.firstIndex(of: viewModel.strategy) ?? 0) + 1
                viewModel.strategy = strategies[next % strategies.count]
            } label: {
                Text(viewModel.strategy.rawValue)
                    .font(.footnote)
                    .frame(minWidth: 48, minHeight: 44)
            }
            .accessibilityLabel("切换曝光策略")
            .accessibilityValue(viewModel.strategy.rawValue)
        }
    }

    private func clearScene() {
        spotStill = nil
        zoneStill = nil
        savedIDs.removeAll()
        cameraManager.cancelMetering()
        if cameraManager.rangefinder.isLocked { cameraManager.toggleDistanceLock() }
        expandedControl = nil
        viewModel.newFrame()
    }

    private var settings: some View {
        NavigationStack {
            Form {
                Section {
                    NavigationLink("测光记录") { ReadingHistoryView(history: history) }
                    Toggle("测光并拍照", isOn: $savePhoto)
                } footer: {
                    Text("单点测光或分区锁定时，自动保存原色取景图和参数到本机。关闭后仅测光。手动多点需单独保存参数。")
                }
                Section("胶片") {
                    Text(viewModel.selectedFilm.name)
                    Picker("拍摄 EI", selection: Binding(get: { viewModel.effectiveISO }, set: viewModel.setEI)) {
                        ForEach([25, 32, 40, 50, 64, 80, 100, 125, 160, 200, 250, 320, 400, 500, 640, 800, 1000, 1250, 1600, 3200, 6400], id: \.self) {
                            Text(String($0)).tag($0)
                        }
                    }
                    Button("恢复标称 ISO \(viewModel.selectedFilm.iso)") { viewModel.setEI(viewModel.selectedFilm.iso) }
                }
                FilmCalibrationView(film: viewModel.selectedFilm, calibration: $viewModel.filmCalibration)
                Section("相机与镜头") {
                    Toggle("仅使用整档", isOn: Binding(get: { viewModel.fullStops }, set: viewModel.setFullStops))
                    Picker("镜头焦距", selection: $focalLength) {
                        ForEach([21, 24, 28, 35, 40, 45, 50, 55, 75, 80, 85, 90, 105, 135, 150, 200], id: \.self) {
                            Text("\($0) mm").tag($0)
                        }
                    }
                    Picker("画幅 · 弥散圈", selection: $circle) {
                        Text("135 · 0.03 mm").tag(0.03)
                        Text("6×6 · 0.05 mm").tag(0.05)
                        Text("6×7 · 0.06 mm").tag(0.06)
                        Text("4×5 · 0.10 mm").tag(0.10)
                    }
                }
                Section("关于 LightMeter") {
                    NavigationLink("隐私与测试反馈") { FeedbackView() }
                }
            }
            .navigationTitle("胶卷与器材")
            .toolbar { Button("完成") { showSettings = false } }
        }
    }

    private var depthReadout: some View {
        VStack(spacing: 6) {
            Button("\(focalLength) mm · 设置镜头") { showSettings = true }
            if let meters = cameraManager.rangefinder.meters,
               let aperture = viewModel.lockedAperture ?? viewModel.selectedPoint?.exposureParams?.aperture ?? (viewModel.currentExposure.ev.isFinite ? viewModel.currentExposure.aperture : nil),
               let depth = ExposureCalculator.depthOfField(meters: meters, focalLength: Double(focalLength), aperture: aperture, circle: circle) {
                let far = depth.far.isInfinite ? "∞" : String(format: "%.2f", depth.far)
                Text(String(format: "%@   景深 %.2f – %@ m", ExposureCalculator.formatAperture(aperture), depth.near, far))
                Text(String(format: "超焦距 %.2f m", depth.hyperfocal)).foregroundStyle(.secondary)
            } else {
                Text("测光或锁定光圈后，测距可查看景深").foregroundStyle(.secondary)
            }
        }
        .font(.footnote.monospacedDigit())
    }

    // MARK: - Actions

    private func saveReading(still: Still? = nil, bulb: LongExposure? = nil) {
        let mode = viewModel.mode
        let previous = bulb == nil ? nil : savedIDs[mode]
        guard var record = viewModel.makeRecord(
            distance: cameraManager.rangefinder.isLocked ? cameraManager.rangefinder.meters : nil,
            focalLength: focalLength, bulb: bulb,
            date: still?.frame.capturedAt ?? frozen?.frame.capturedAt ?? Date(),
            id: previous ?? UUID()) else { return }
        let photo = still.map {
            PreviewPhoto(source: $0.image, viewToSensor: $0.frame.viewToSensor,
                         compensation: viewModel.previewCompensation)
        }
        record.presentationTime = (still ?? frozen)?.frame.presentationTime
        record.sessionGeneration = (still ?? frozen)?.frame.sessionGeneration
        if still != nil { savedIDs[mode] = record.id }
        history.save(record, photo: photo)
    }

    private func measure(at location: CGPoint) {
        guard viewModel.canAddMeteringPoint, !cameraManager.isMetering, !history.saving else { return }
        let mode = viewModel.mode
        let includePhoto = mode == .spot && savePhoto
        Task {
            let reading: CameraMeteringReading
            var still: Still?
            if includePhoto {
                guard let capture = await cameraManager.meterWithFrame(at: location) else { return }
                reading = capture.reading
                still = (capture.frame, capture.image)
            } else {
                guard let result = await cameraManager.meter(at: location) else { return }
                reading = result
            }
            guard viewModel.mode == mode, scenePhase != .background else { return }
            viewModel.addMeteringPoint(x: location.x, y: location.y, ev100: reading.ev100,
                                       rawEV100: reading.rawEV100, cameraID: reading.cameraID)
            if let still {
                spotStill = still
                saveReading(still: still)
            }
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        }
    }

    private func toggle(_ control: Control) {
        expandedControl = expandedControl == control ? nil : control
    }
}

private struct FeedbackView: View {
    @State private var copied = false

    private var version: String {
        let info = Bundle.main.infoDictionary
        let release = info?["CFBundleShortVersionString"] as? String ?? "—"
        let build = info?["CFBundleVersion"] as? String ?? "—"
        return "LightMeter \(release) (\(build))"
    }

    var body: some View {
        List {
            Section("测试反馈") {
                Text(version)
                Text("在 TestFlight 中打开 LightMeter，选择发送反馈。可粘贴下方模板，补充复现步骤。提交前请检查截图中是否有私人信息。")
                Button {
                    UIPasteboard.general.setItems([["public.utf8-plain-text": """
                    \(version)
                    iPhone 型号与 iOS 版本：
                    测光模式、胶片和 EI：
                    操作步骤：
                    预期结果：
                    实际结果：
                    对照测光表读数（可选）：
                    """]], options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(600)])
                    copied = true
                } label: {
                    Label(copied ? "已复制反馈模板" : "复制反馈模板", systemImage: "doc.on.doc")
                }
            }
            Section("隐私") {
                Text("相机画面和深度数据在设备上处理。开启测光并拍照后，单点测光和分区锁定会把取景照片存入 App。可在测光记录中左滑删除。可在系统设置中关闭相机权限。")
                Text("胶片标定、偏好和你主动记录的拍摄参数保存在本机。删除 App 会移除本机应用数据。LightMeter 不上传画面或记录，也不进行广告追踪。")
                Text("复制模板只写入本机剪贴板，10 分钟后过期。只有你主动通过 TestFlight 提交反馈，开发者才会收到反馈内容。")
            }
        }
        .navigationTitle("隐私与测试反馈")
    }
}
