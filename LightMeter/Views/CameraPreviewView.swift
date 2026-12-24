import SwiftUI
import AVFoundation

// MARK: - Camera Preview View

/// 相机预览视图（真实相机）
/// 使用 AVCaptureVideoPreviewLayer 显示实时相机画面
struct CameraPreviewView: View {

    // MARK: - Properties

    /// 相机会话（从外部传入）
    let session: AVCaptureSession

    /// 测光点数组
    let meteringPoints: [MeteringPoint]

    /// 选中的测光点 ID
    let selectedPointId: UUID?

    /// 点击预览的回调
    let onTap: (CGPoint) -> Void

    /// 点击测光点的回调
    let onPointTap: (MeteringPoint) -> Void

    var mode: ViewfinderMode = .metering
    var isDistanceLocked = false
    var cameraError: String?
    var onRetryCamera: () -> Void = {}
    var isSessionRunning = false
    var previewRevision = 0
    var onPreviewStateChange: (Bool) -> Void = { _ in }
    var onPreviewLayerAvailable: (AVCaptureVideoPreviewLayer) -> Void = { _ in }
    var isMetering = false
    var showMeteringBanner: Bool? = nil
    var meteringMessage: String?
    var previewCompensation = 0.0
    var assistDisplay: PreviewAssistDisplay?
    var frozen: (frame: ZoneFrame, image: CGImage)?
    var assistMode: PreviewAssist.Mode = .off
    var simulationKey: String? = nil
    var effects = FilmEffects()
    var shutterController: ShutterController? = nil
    var reduceMotion = false

    // MARK: - Body

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                // 相机预览层
                if isSessionRunning {
                    // Attach only after inputs/outputs are committed and startRunning returns.
                    CameraPreviewLayer(session: session, onPreviewStateChange: onPreviewStateChange,
                                       onPreviewLayerAvailable: onPreviewLayerAvailable)
                        .id(previewRevision)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .overlay {
                            (previewCompensation > 0 ? Color.white : Color.black)
                                .opacity(ExposureCalculator.previewOverlayOpacity(stops: previewCompensation))
                                .allowsHitTesting(false)
                        }
                        .overlay {
                            if let assistDisplay, mode != .rangefinder {
                                PreviewAssistOverlay(display: assistDisplay, simulationKey: simulationKey, compensation: previewCompensation)
                                    .allowsHitTesting(false)
                                    .accessibilityHidden(true)
                            }
                        }
                } else {
                    Color.black
                }
                if let frozen {
                    FrozenPreview(frame: frozen.frame, image: frozen.image, mode: assistMode,
                                  compensation: previewCompensation, simulationKey: simulationKey, effects: effects)
                        .id(ObjectIdentifier(frozen.frame))
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }

                // 测光点标记覆盖层
                if mode == .metering && frozen == nil {
                    meteringPointsOverlay(in: geometry)
                } else if mode == .spot {
                    if let shutterController {
                        SpotReticleOverlay(
                            controller: shutterController,
                            isMetering: isMetering,
                            reduceMotion: reduceMotion
                        )
                    } else {
                        ZStack {
                            SpotCorners()
                                .stroke(isMetering ? MeterStyle.vermilion : MeterStyle.paper, lineWidth: 1.5)
                                .frame(width: 46, height: 46)
                            // Single central aiming point.
                            Circle()
                                .fill(MeterStyle.vermilion)
                                .frame(width: 4, height: 4)
                        }
                        .shadow(color: .black.opacity(0.6), radius: 2)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                    }
                } else if mode == .rangefinder {
                    CenterRangefinderView(isLocked: isDistanceLocked)
                }

                // Mechanical focal-plane dual curtain (strictly inside clipped viewfinder).
                if mode == .spot, let shutterController {
                    ShutterCurtainOverlay(
                        controller: shutterController,
                        cameraIsMetering: isMetering,
                        reduceMotion: reduceMotion
                    )
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .clipped()
            .contentShape(Rectangle())
            .onTapGesture { location in
                // 将点击坐标转换为归一化坐标 (0~1)
                guard mode == .metering else { return }
                let normalizedPoint = CGPoint(
                    x: location.x / geometry.size.width,
                    y: location.y / geometry.size.height
                )
                onTap(normalizedPoint)
            }
            .overlay(alignment: .top) {
                if let cameraError {
                    VStack(spacing: 8) {
                        Text(cameraError)
                            .font(.system(size: 13))
                            .multilineTextAlignment(.center)
                        Button("重试相机", action: onRetryCamera)
                            .buttonStyle(.bordered)
                    }
                    .foregroundStyle(.white)
                    .padding(12)
                    .background(.black.opacity(0.8), in: RoundedRectangle(cornerRadius: 8))
                    .padding(16)
                } else if !isSessionRunning || (showMeteringBanner ?? isMetering) {
                    ProgressView((showMeteringBanner ?? isMetering) ? String(localized: "正在测光…") : String(localized: "正在启动相机…"))
                        .tint(.white)
                        .foregroundStyle(.white)
                        .padding(16)
                } else if let meteringMessage {
                    Text(meteringMessage)
                        .font(.system(size: 13))
                        .foregroundStyle(.white)
                        .padding(12)
                        .background(.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 8))
                        .padding(16)
                }
            }
            .overlay(alignment: .topTrailing) {
                if abs(previewCompensation) > 0.01 {
                    Text(String(format: NSLocalizedString("模拟预览 %+.1f EV", comment: ""), locale: .current, previewCompensation))
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(.white)
                        .padding(8)
                        .background(.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 6))
                        .padding(12)
                        .allowsHitTesting(false)
                }
            }
        }
    }

    // MARK: - Subviews

    /// 测光点覆盖层
    private func meteringPointsOverlay(in geometry: GeometryProxy) -> some View {
        ForEach(meteringPoints) { point in
            MeteringPointView(
                point: point,
                isSelected: selectedPointId == point.id,
                containerSize: geometry.size,
                onTap: {
                    onPointTap(point)
                }
            )
        }
    }
}

// MARK: - Camera Preview Layer

/// 相机预览层包装器
/// 将 AVCaptureVideoPreviewLayer 包装为 SwiftUI 视图
private struct CameraPreviewLayer: UIViewRepresentable {

    let session: AVCaptureSession
    let onPreviewStateChange: (Bool) -> Void
    let onPreviewLayerAvailable: (AVCaptureVideoPreviewLayer) -> Void

    func makeUIView(context: Context) -> VideoPreviewView {
        let view = VideoPreviewView()
        view.configureVideoGravity()
        view.connect(session, onPreviewStateChange: onPreviewStateChange)
        onPreviewLayerAvailable(view.videoPreviewLayer)
        return view
    }

    func updateUIView(_ uiView: VideoPreviewView, context: Context) {
        uiView.connect(session, onPreviewStateChange: onPreviewStateChange)
        onPreviewLayerAvailable(uiView.videoPreviewLayer)
        uiView.setNeedsLayout()
    }
}

// MARK: - Video Preview View

/// 视频预览视图
/// 包装 AVCaptureVideoPreviewLayer 的 UIView 子类
private class VideoPreviewView: UIView {
    private var previewObservation: NSKeyValueObservation?
    private var onPreviewStateChange: ((Bool) -> Void)?

    override class var layerClass: AnyClass {
        return AVCaptureVideoPreviewLayer.self
    }

    var videoPreviewLayer: AVCaptureVideoPreviewLayer {
        return layer as! AVCaptureVideoPreviewLayer
    }

    func connect(_ session: AVCaptureSession, onPreviewStateChange: @escaping (Bool) -> Void) {
        self.onPreviewStateChange = onPreviewStateChange
        if videoPreviewLayer.session !== session {
            // AVFoundation can spin the main run loop while adding a preview layer.
            // Finish SwiftUI's current layout transaction before connecting.
            DispatchQueue.main.async { [weak self, weak session] in
                guard let self, let session, self.videoPreviewLayer.session !== session else { return }
                self.videoPreviewLayer.session = session
                self.setNeedsLayout()
            }
        }
        if previewObservation == nil {
            previewObservation = videoPreviewLayer.observe(\.isPreviewing, options: [.initial, .new]) { [weak self] layer, _ in
                let visible = layer.isPreviewing
                Task { @MainActor [weak self] in
                    self?.onPreviewStateChange?(visible)
                }
            }
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let scene = window?.windowScene, let connection = videoPreviewLayer.connection else { return }
        let orientation: UIInterfaceOrientation
        if #available(iOS 26, *) { orientation = scene.effectiveGeometry.interfaceOrientation }
        else { orientation = scene.interfaceOrientation }
        let angle: CGFloat
        switch orientation {
        case .landscapeLeft: angle = 180
        case .landscapeRight: angle = 0
        case .portraitUpsideDown: angle = 270
        default: angle = 90
        }
        if #available(iOS 17, *), connection.videoRotationAngle != angle,
           connection.isVideoRotationAngleSupported(angle) {
            connection.videoRotationAngle = angle
        }
    }

    /// 配置视频重力为填满模式
    func configureVideoGravity() {
        videoPreviewLayer.videoGravity = .resizeAspectFill
    }
}

// MARK: - Preview

@available(iOS 17.0, *)
#Preview("Camera Preview") {
    @Previewable @State var points: [MeteringPoint] = [
        MeteringPoint(x: 0.25, y: 0.31, color: "#34C759", zone: 4, ev: 11.5, isSelected: true),
        MeteringPoint(x: 0.64, y: 0.42, color: "#FF9500", zone: 5, ev: 12.5, isSelected: false),
        MeteringPoint(x: 0.46, y: 0.62, color: "#FF3B30", zone: 6, ev: 13.5, isSelected: false)
    ]

    // Preview uses an empty AVCaptureSession
    CameraPreviewView(
        session: AVCaptureSession(),
        meteringPoints: points,
        selectedPointId: points.first?.id,
        onTap: { location in
            print("Tapped at: \(location)")
            let colorIndex = points.count % MeteringPoint.colors.count
            // location is now normalized (0~1), pass directly
            let newPoint = MeteringPoint(
                x: location.x,
                y: location.y,
                color: MeteringPoint.colors[colorIndex],
                zone: Int.random(in: 3...8),
                ev: Double.random(in: 10...15)
            )
            points.append(newPoint)
        },
        onPointTap: { point in
            print("Selected point: \(point.id)")
        }
    )
}

private struct PreviewAssistOverlay: View {
    @ObservedObject var display: PreviewAssistDisplay
    let simulationKey: String?
    let compensation: Double

    var body: some View {
        GeometryReader { _ in
            if let film = display.simulation, film.key == simulationKey, film.compensation == compensation {
                // Opaque render replaces the fallback exposure approximation underneath.
                mapped(film.image, transform: film.transform)
            }
            if let frame = display.frame {
                mapped(frame.image, transform: frame.transform)
            }
        }
    }

    private func mapped(_ image: CGImage, transform: CGAffineTransform) -> some View {
        Image(decorative: image, scale: 1)
            .resizable()
            .interpolation(.none)
            .frame(width: CGFloat(image.width), height: CGFloat(image.height))
            .transformEffect(transform)
    }
}

private struct FrozenPreview: View {
    let frame: ZoneFrame
    let image: CGImage
    let mode: PreviewAssist.Mode
    let compensation: Double
    let simulationKey: String?
    let effects: FilmEffects
    private struct Rendering: Equatable {
        let effects: FilmEffects
        let mode: PreviewAssist.Mode
        let compensation: Double
        let key: String?
    }
    @State private var rendered: (settings: Rendering, simulation: CGImage?, overlay: CGImage?)?

    var body: some View {
        let request = Rendering(effects: effects, mode: mode, compensation: compensation, key: simulationKey)
        GeometryReader { proxy in
            Color.black
            if rendered?.settings == request, let simulation = rendered?.simulation {
                mapped(simulation, size: proxy.size)
            } else {
                mapped(image, size: proxy.size)
                (compensation > 0 ? Color.white : Color.black)
                    .opacity(ExposureCalculator.previewOverlayOpacity(stops: compensation))
            }
            if rendered?.settings == request, let overlay = rendered?.overlay {
                mapped(overlay, size: proxy.size)
            }
        }
        .task(id: request) {
            guard request.mode != .off || request.key != nil else {
                rendered = nil
                return
            }
            let result = await Task.detached(priority: .userInitiated) { [frame, image] in
                let film = request.key.flatMap {
                    FilmRenderer.render(image, key: $0, compensation: request.compensation,
                                        effects: request.effects.framed(image, crop: frame.viewToSensor))
                }
                let settings = PreviewAssist(mode: request.mode, compensation: request.compensation)
                return (film, request.mode == .off ? nil : frame.overlay(settings))
            }.value
            if !Task.isCancelled { rendered = (request, result.0, result.1) }
        }
    }

    private func mapped(_ source: CGImage, size: CGSize) -> some View {
        Image(decorative: source, scale: 1)
            .resizable()
            .frame(width: CGFloat(source.width), height: CGFloat(source.height))
            .transformEffect(frame.transform(image: source, size: size))
    }
}

private struct SpotReticleOverlay: View {
    @ObservedObject var controller: ShutterController
    let isMetering: Bool
    let reduceMotion: Bool

    var body: some View {
        TimelineView(.animation(paused: !controller.needsFrames)) { _ in
            let frame = controller.frame(cameraIsMetering: isMetering, reduceMotion: reduceMotion)
            let cornerColor = ShutterPalette.mixSpotColor(
                vermilionMix: frame.spotVermilionMix,
                warmMix: frame.spotWarmMix
            )
            ZStack {
                SpotCorners()
                    .stroke(cornerColor, lineWidth: 1.5)
                    .frame(width: frame.spotSize, height: frame.spotSize)
                // Single central aiming point.
                Circle()
                    .fill(MeterStyle.vermilion)
                    .frame(width: 4, height: 4)
            }
            .shadow(color: .black.opacity(0.6), radius: 2)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct SpotCorners: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        for x in [rect.minX, rect.maxX] {
            for y in [rect.minY, rect.maxY] {
                path.move(to: CGPoint(x: x + (x == rect.minX ? 10 : -10), y: y))
                path.addLine(to: CGPoint(x: x, y: y))
                path.addLine(to: CGPoint(x: x, y: y + (y == rect.minY ? 10 : -10)))
            }
        }
        return path
    }
}
