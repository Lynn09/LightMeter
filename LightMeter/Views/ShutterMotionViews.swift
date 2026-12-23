import SwiftUI
import QuartzCore

// MARK: - Main-Actor Shutter Controller

/// Bridges the pure deterministic `ShutterCoordinator` state machine to SwiftUI's
/// `TimelineView` and Core Haptics / UIKit haptics without blocking the main thread.
@MainActor
final class ShutterController: ObservableObject {
    @Published private(set) var needsFrames = false
    @Published private(set) var isAnimating = false
    @Published private(set) var isMeasuring = false

    private(set) var coordinator = ShutterCoordinator()
    private let haptics = ShutterHaptics()
    private var milestoneTask: Task<Void, Never>?
    private var detentTask: Task<Void, Never>?

    var isBlockingTrigger: Bool {
        isMeasuring || isAnimating
    }

    func prepareHaptics() {
        haptics.prepare()
    }

    func isCurrentShot(_ token: UInt64) -> Bool {
        coordinator.activeMeasurementToken == token
    }

    func shouldShowSlowMeteringBanner(cameraIsMetering: Bool) -> Bool {
        coordinator.shouldShowSlowMeteringBanner(at: CACurrentMediaTime(), cameraIsMetering: cameraIsMetering)
    }

    func canResumeFromFrozen(historySaving: Bool, cameraIsMetering: Bool) -> Bool {
        coordinator.canResumeFromFrozen(
            at: CACurrentMediaTime(),
            historySaving: historySaving,
            cameraIsMetering: cameraIsMetering
        )
    }

    /// Starts the 0.75x mechanical shutter cycle and returns the shot token synchronously
    /// so the caller launches real exposure measurement on the exact same event.
    func beginShot(
        cameraReady: Bool,
        historySaving: Bool,
        inSpotMode: Bool,
        reduceMotion: Bool
    ) -> UInt64? {
        let now = CACurrentMediaTime()
        coordinator.settleIfExpired(at: now)
        guard let token = coordinator.beginShot(
            at: now,
            cameraReady: cameraReady,
            historySaving: historySaving,
            inSpotMode: inSpotMode,
            reduceMotion: reduceMotion
        ) else {
            return nil
        }

        milestoneTask?.cancel()
        detentTask?.cancel()
        isMeasuring = true
        isAnimating = true
        needsFrames = true

        if reduceMotion {
            haptics.playReduceMotionConfirm()
            scheduleReduceMotionSettle(token: token, startedAt: now)
        } else {
            haptics.playPress()
            scheduleCycleMilestones(token: token, startedAt: now)
        }
        return token
    }

    /// Reports real measurement completion immediately (never delays the exposure result).
    @discardableResult
    func completeMeasurement(
        token: UInt64,
        succeeded: Bool,
        frozeFrame: Bool,
        reduceMotion: Bool
    ) -> ShutterCoordinator.CompletionOutcome {
        let now = CACurrentMediaTime()
        let outcome = coordinator.completeMeasurement(
            token: token,
            at: now,
            succeeded: succeeded,
            frozeFrame: frozeFrame
        )
        guard outcome != .ignoredStale else { return .ignoredStale }

        isMeasuring = coordinator.isMeasuring

        switch outcome {
        case .committed(let elapsedMs, _, let triggeredSlowDetent):
            #if DEBUG
            print(String(format: "[LightMeter shutter] token=%llu committed elapsed=%.1fms slowDetent=%@",
                         token, elapsedMs, triggeredSlowDetent ? "yes" : "no"))
            #endif
            if triggeredSlowDetent {
                haptics.playSlowResultCommitted()
                needsFrames = true
                scheduleDetentSettle(startedAt: now)
            } else if reduceMotion && !coordinator.isAnimating(at: now) {
                haptics.playSlowResultCommitted()
            }
            refreshFrameState(at: now)

        case .failed(let elapsedMs, let abortedBeforeHit):
            #if DEBUG
            print(String(format: "[LightMeter shutter] token=%llu failed elapsed=%.1fms abortedBeforeHit=%@",
                         token, elapsedMs, abortedBeforeHit ? "yes" : "no"))
            #endif
            haptics.playFailure()
            if abortedBeforeHit {
                milestoneTask?.cancel()
                isAnimating = true
                needsFrames = true
                scheduleEarlyReleaseSettle(startedAt: now)
            } else {
                refreshFrameState(at: now)
            }

        case .ignoredStale:
            break
        }
        return outcome
    }

    func cancel(clearFrozen: Bool = false) {
        milestoneTask?.cancel()
        milestoneTask = nil
        detentTask?.cancel()
        detentTask = nil
        coordinator.cancel(at: CACurrentMediaTime(), clearFrozen: clearFrozen)
        isMeasuring = false
        isAnimating = false
        needsFrames = false
    }

    func resumeFromFrozen(historySaving: Bool, cameraIsMetering: Bool) -> Bool {
        let now = CACurrentMediaTime()
        coordinator.settleIfExpired(at: now)
        guard coordinator.resumeFromFrozen(
            at: now,
            historySaving: historySaving,
            cameraIsMetering: cameraIsMetering
        ) else {
            return false
        }
        milestoneTask?.cancel()
        milestoneTask = nil
        detentTask?.cancel()
        detentTask = nil
        isMeasuring = false
        isAnimating = false
        needsFrames = false
        haptics.playResume()
        return true
    }

    func syncExternalFrozen(_ frozen: Bool) {
        coordinator.syncExternalFrozen(frozen)
    }

    /// Pure read-only evaluation invoked inside localized TimelineViews.
    func frame(at now: TimeInterval = CACurrentMediaTime(), cameraIsMetering: Bool, reduceMotion: Bool) -> ShutterFrame {
        coordinator.frame(at: now, cameraIsMetering: cameraIsMetering, reduceMotion: reduceMotion)
    }

    // MARK: - Private Milestone Scheduling

    private func scheduleCycleMilestones(token: UInt64, startedAt: TimeInterval) {
        milestoneTask = Task { @MainActor [weak self] in
            // 1. 48 ms Hit milestone (curtain sweep start + rigid impulse haptic).
            await Self.sleepUntil(startedAt + ShutterMotionSpec.hitMs / 1000.0)
            guard let self, !Task.isCancelled else { return }
            if case .cycle(let activeToken, _, _) = self.coordinator.motion, activeToken == token {
                self.haptics.playHit()
            } else {
                return
            }

            // 2. 136 ms Rear curtain open milestone (release detent haptic).
            await Self.sleepUntil(startedAt + ShutterMotionSpec.curtainEndMs / 1000.0)
            guard !Task.isCancelled else { return }
            if case .cycle(let activeToken, _, _) = self.coordinator.motion, activeToken == token {
                self.haptics.playCurtainOpen()
            } else {
                return
            }

            // 3. ~353.3 ms Rebound settled.
            await Self.sleepUntil(startedAt + (ShutterMotionSpec.totalDurationMs + 2.0) / 1000.0)
            guard !Task.isCancelled else { return }
            self.refreshFrameState(at: CACurrentMediaTime())
        }
    }

    private func scheduleReduceMotionSettle(token: UInt64, startedAt: TimeInterval) {
        milestoneTask = Task { @MainActor [weak self] in
            await Self.sleepUntil(startedAt + (ShutterMotionSpec.reduceMotionConfirmMs + 2.0) / 1000.0)
            guard let self, !Task.isCancelled else { return }
            if case .cycle(let activeToken, _, _) = self.coordinator.motion, activeToken == token {
                self.refreshFrameState(at: CACurrentMediaTime())
            }
        }
    }

    private func scheduleEarlyReleaseSettle(startedAt: TimeInterval) {
        milestoneTask = Task { @MainActor [weak self] in
            await Self.sleepUntil(startedAt + (ShutterMotionSpec.cancelReleaseMs + 2.0) / 1000.0)
            guard let self, !Task.isCancelled else { return }
            self.refreshFrameState(at: CACurrentMediaTime())
        }
    }

    private func scheduleDetentSettle(startedAt: TimeInterval) {
        detentTask?.cancel()
        detentTask = Task { @MainActor [weak self] in
            await Self.sleepUntil(startedAt + (ShutterMotionSpec.resultDetentMs + 2.0) / 1000.0)
            guard let self, !Task.isCancelled else { return }
            self.refreshFrameState(at: CACurrentMediaTime())
        }
    }

    private func refreshFrameState(at now: TimeInterval) {
        coordinator.settleIfExpired(at: now)
        isAnimating = coordinator.isAnimating(at: now)
        needsFrames = coordinator.needsDisplayFrames(at: now)
    }

    private static func sleepUntil(_ targetMediaTime: TimeInterval) async {
        let remaining = targetMediaTime - CACurrentMediaTime()
        guard remaining > 0 else { return }
        let nanos = UInt64(remaining * 1_000_000_000)
        try? await Task.sleep(nanoseconds: nanos)
    }
}

// MARK: - Color Mixing Helper

enum ShutterPalette {
    static func mixRingColor(vermilionMix: Double) -> Color {
        let k = ShutterMotionSpec.clamp(vermilionMix, 0.0, 1.0)
        // Resting #393A3D -> Vermilion #E04624
        let r = ShutterMotionSpec.lerp(0.224, 0.878, k)
        let g = ShutterMotionSpec.lerp(0.227, 0.275, k)
        let b = ShutterMotionSpec.lerp(0.239, 0.141, k)
        return Color(red: r, green: g, blue: b)
    }

    static func mixSpotColor(vermilionMix: Double, warmMix: Double) -> Color {
        let w = ShutterMotionSpec.clamp(warmMix, 0.0, 1.0)
        let baseR = ShutterMotionSpec.lerp(0.937, 0.953, w)
        let baseG = ShutterMotionSpec.lerp(0.925, 0.937, w)
        let baseB = ShutterMotionSpec.lerp(0.886, 0.902, w)
        let v = ShutterMotionSpec.clamp(vermilionMix, 0.0, 1.0)
        return Color(
            red: ShutterMotionSpec.lerp(baseR, 0.878, v),
            green: ShutterMotionSpec.lerp(baseG, 0.275, v),
            blue: ShutterMotionSpec.lerp(baseB, 0.141, v)
        )
    }

    static func mixReadoutColor(bright: Double, locked: Bool) -> Color {
        if locked { return MeterStyle.paperWhite }
        let k = ShutterMotionSpec.clamp(bright, 0.0, 1.0)
        return Color(
            red: ShutterMotionSpec.lerp(0.937, 0.953, k),
            green: ShutterMotionSpec.lerp(0.925, 0.937, k),
            blue: ShutterMotionSpec.lerp(0.886, 0.902, k)
        )
    }
}

// MARK: - Viewfinder Focal-Plane Dual Curtain Overlay

/// Strictly clipped to the viewfinder bounds; renders at display refresh rate ONLY while active.
struct ShutterCurtainOverlay: View {
    @ObservedObject var controller: ShutterController
    let cameraIsMetering: Bool
    let reduceMotion: Bool

    var body: some View {
        TimelineView(.animation(paused: !controller.needsFrames)) { _ in
            let frame = controller.frame(cameraIsMetering: cameraIsMetering, reduceMotion: reduceMotion)
            if frame.curtainOpacity > 0.001 || frame.railAlpha > 0.001
                || frame.afterglowAlpha > 0.001 || frame.framePulseAlpha > 0.001 {
                CurtainCanvas(frame: frame)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct CurtainCanvas: View {
    let frame: ShutterFrame

    var body: some View {
        Canvas(opaque: false, colorMode: .nonLinear, rendersAsynchronously: false) { context, size in
            guard size.width > 0, size.height > 0 else { return }

            // 1. Focal-plane dual curtain sheet (matte graphite #111214, peak 88% opacity, micro-ribbed texture).
            if frame.curtainOpacity > 0.001 && frame.curtainCoverage > 0.001 {
                let topY = CGFloat(frame.rearTop) * size.height
                let sheetHeight = CGFloat(frame.curtainCoverage) * size.height
                let sheetRect = CGRect(x: 0, y: topY, width: size.width, height: sheetHeight)

                let baseGradient = Gradient(stops: [
                    .init(color: Color(red: 0.067, green: 0.071, blue: 0.078, opacity: 0.96 * frame.curtainOpacity), location: 0.0),
                    .init(color: Color(red: 0.082, green: 0.086, blue: 0.098, opacity: 0.94 * frame.curtainOpacity), location: 0.5),
                    .init(color: Color(red: 0.059, green: 0.063, blue: 0.071, opacity: 0.98 * frame.curtainOpacity), location: 1.0)
                ])
                context.fill(
                    Path(sheetRect),
                    with: .linearGradient(
                        baseGradient,
                        startPoint: CGPoint(x: 0, y: sheetRect.minY),
                        endPoint: CGPoint(x: 0, y: sheetRect.maxY)
                    )
                )

                // Subtle horizontal micro-ribbed shutter cloth/titanium lines (O(1) dashed stroke clipped to sheet).
                var ribContext = context
                ribContext.clip(to: Path(sheetRect))
                var ribLine = Path()
                ribLine.move(to: CGPoint(x: size.width * 0.5, y: floor(sheetRect.minY)))
                ribLine.addLine(to: CGPoint(x: size.width * 0.5, y: ceil(sheetRect.maxY)))
                ribContext.stroke(
                    ribLine,
                    with: .color(MeterStyle.paper.opacity(0.022 * frame.curtainOpacity)),
                    style: StrokeStyle(lineWidth: size.width, lineCap: .butt, dash: [1, 1], dashPhase: 0)
                )
                ribContext.stroke(
                    ribLine,
                    with: .color(Color.black.opacity(0.24 * frame.curtainOpacity)),
                    style: StrokeStyle(lineWidth: size.width, lineCap: .butt, dash: [1, 1], dashPhase: 1)
                )

                // Leading metallic warm-ivory blade edge (1.5 pt).
                if frame.frontBladeAlpha > 0.001 {
                    let bladeH: CGFloat = 1.5
                    let bladeY = max(sheetRect.minY, sheetRect.maxY - bladeH)
                    let bladeRect = CGRect(x: 0, y: bladeY, width: size.width, height: bladeH)
                    let bladeAlpha = frame.frontBladeAlpha
                    let bladeGrad = Gradient(stops: [
                        .init(color: MeterStyle.paper.opacity(0.22 * bladeAlpha), location: 0.0),
                        .init(color: MeterStyle.paper.opacity(0.56 * bladeAlpha), location: 0.18),
                        .init(color: MeterStyle.paper.opacity(0.56 * bladeAlpha), location: 0.82),
                        .init(color: MeterStyle.paper.opacity(0.22 * bladeAlpha), location: 1.0)
                    ])
                    context.fill(
                        Path(CGRect(x: 0, y: bladeY + bladeH, width: size.width, height: 3.0)),
                        with: .color(Color.black.opacity(0.35 * bladeAlpha))
                    )
                    context.fill(
                        Path(bladeRect),
                        with: .linearGradient(
                            bladeGrad,
                            startPoint: CGPoint(x: 0, y: bladeY),
                            endPoint: CGPoint(x: size.width, y: bladeY)
                        )
                    )
                }

                // Trailing blade edge as rear curtain opens (1.5 pt).
                if frame.rearBladeAlpha > 0.001 {
                    let bladeRect = CGRect(x: 0, y: sheetRect.minY, width: size.width, height: 1.5)
                    let bladeAlpha = frame.rearBladeAlpha
                    let rearGrad = Gradient(stops: [
                        .init(color: MeterStyle.paper.opacity(0.08 * bladeAlpha), location: 0.0),
                        .init(color: MeterStyle.paper.opacity(0.24 * bladeAlpha), location: 0.24),
                        .init(color: MeterStyle.paper.opacity(0.24 * bladeAlpha), location: 0.76),
                        .init(color: MeterStyle.paper.opacity(0.08 * bladeAlpha), location: 1.0)
                    ])
                    context.fill(
                        Path(bladeRect),
                        with: .linearGradient(
                            rearGrad,
                            startPoint: CGPoint(x: 0, y: sheetRect.minY),
                            endPoint: CGPoint(x: size.width, y: sheetRect.minY)
                        )
                    )
                }
            }

            // 2. Side 1 pt vermilion film-gate rail glints.
            if frame.railAlpha > 0.001 {
                let a = frame.railAlpha
                let railGrad = Gradient(stops: [
                    .init(color: MeterStyle.vermilion.opacity(0.35 * a), location: 0.0),
                    .init(color: MeterStyle.vermilion.opacity(1.0 * a), location: 0.45),
                    .init(color: MeterStyle.vermilion.opacity(0.95 * a), location: 0.75),
                    .init(color: MeterStyle.vermilion.opacity(0.35 * a), location: 1.0)
                ])
                let leftRect = CGRect(x: 0, y: 0, width: 1, height: size.height)
                let rightRect = CGRect(x: size.width - 1, y: 0, width: 1, height: size.height)
                context.fill(
                    Path(leftRect),
                    with: .linearGradient(railGrad, startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height))
                )
                context.fill(
                    Path(rightRect),
                    with: .linearGradient(railGrad, startPoint: CGPoint(x: size.width, y: 0), endPoint: CGPoint(x: size.width, y: size.height))
                )
            }

            // 3. Restrained warm-ivory optical afterglow veil (peak 0.08 -> 0).
            if frame.afterglowAlpha > 0.0005 {
                let center = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
                let radius = max(size.width, size.height) * 0.65
                let glowGrad = Gradient(stops: [
                    .init(color: MeterStyle.paper.opacity(frame.afterglowAlpha), location: 0.0),
                    .init(color: MeterStyle.paper.opacity(frame.afterglowAlpha * 0.72), location: 1.0)
                ])
                context.fill(
                    Path(CGRect(origin: .zero, size: size)),
                    with: .radialGradient(glowGrad, center: center, startRadius: 0, endRadius: radius)
                )
            }

            // 4. 1 pt viewfinder frame-lock pulse.
            if frame.framePulseAlpha > 0.001 {
                let borderRect = CGRect(origin: .zero, size: size).insetBy(dx: 0.5, dy: 0.5)
                context.stroke(
                    Path(borderRect),
                    with: .color(MeterStyle.paper.opacity(0.65 * frame.framePulseAlpha)),
                    lineWidth: 1
                )
            }
        }
    }
}

// MARK: - Mechanical Spot Shutter Button

/// 60x60pt domed metal shutter control driven by touch-down for immediate 0.75x motion + measurement overlap.
struct MechanicalShutterButton: View {
    @ObservedObject var controller: ShutterController
    let isFrozen: Bool
    let isMetering: Bool
    let isDisabled: Bool
    let savePhoto: Bool
    let reduceMotion: Bool
    let onTrigger: () -> Void
    let onResume: () -> Void

    private enum ActiveGesture {
        case none
        case trigger
        case resume
        case ignored
    }

    @State private var activeGesture: ActiveGesture = .none
    @State private var pressingResume = false
    @GestureState private var isTouchDown = false

    var body: some View {
        TimelineView(.animation(paused: !controller.needsFrames)) { _ in
            let frame = controller.frame(cameraIsMetering: isMetering, reduceMotion: reduceMotion)
            ShutterKnob(
                frame: frame,
                resumePressed: pressingResume && !reduceMotion,
                reduceMotion: reduceMotion
            )
            .frame(width: 60, height: 60)
            .opacity(isDisabled && !controller.isAnimating && !isMetering && !isFrozen ? 0.55 : 1.0)
        }
        .contentShape(Circle())
        .gesture(
            DragGesture(minimumDistance: 0, coordinateSpace: .local)
                .updating($isTouchDown) { _, state, _ in
                    state = true
                }
                .onChanged { value in
                    let inBounds = hitContains(value.location)
                    if activeGesture == .none {
                        if isDisabled {
                            activeGesture = .ignored
                        } else if isFrozen {
                            activeGesture = .resume
                            pressingResume = inBounds
                        } else {
                            activeGesture = .trigger
                            // Single valid touch-down event: starts motion + real exposure measurement immediately.
                            onTrigger()
                        }
                    } else if activeGesture == .resume {
                        pressingResume = inBounds && !isDisabled
                    }
                }
                .onEnded { value in
                    let shouldResume = activeGesture == .resume
                        && isFrozen
                        && pressingResume
                        && hitContains(value.location)
                        && !isDisabled
                    activeGesture = .none
                    pressingResume = false
                    if shouldResume {
                        onResume()
                    }
                }
        )
        .onChange(of: isTouchDown) { down in
            if !down {
                activeGesture = .none
                pressingResume = false
            }
        }
        .onDisappear {
            activeGesture = .none
            pressingResume = false
        }
        .allowsHitTesting(!isDisabled || isTouchDown)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(
            isFrozen
                ? String(localized: "继续取景")
                : savePhoto ? String(localized: "测光并拍照") : String(localized: "中央测光")
        )
        .accessibilityAction {
            guard !isDisabled else { return }
            if isFrozen {
                onResume()
            } else {
                onTrigger()
            }
        }
    }

    private func hitContains(_ point: CGPoint) -> Bool {
        // Generous 12pt forgiveness slop around the 60x60pt circular knob for resume tap release.
        let dx = point.x - 30
        let dy = point.y - 30
        return (dx * dx + dy * dy) <= (42 * 42)
    }
}
