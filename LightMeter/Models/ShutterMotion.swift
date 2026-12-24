import Foundation

// MARK: - Shutter Motion Specification (0.75x Prototype Timing)

/// Deterministic timing and physics specification for the Calm B mechanical shutter.
///
/// The approved reference prototype runs at 0.75x speed (all durations divided by 0.75):
/// - Press down:       0.0 ms ->  48.0 ms  (36 ms / 0.75)
/// - Dual curtain hit: 48.0 ms -> 136.0 ms (66 ms / 0.75 = 88.0 ms)
/// - Damped rebound:  136.0 ms -> 353.33 ms (163 ms / 0.75 = 217.33 ms)
/// - Total cycle:     ~353.33 ms           (265 ms / 0.75)
enum ShutterMotionSpec {
    static let speedScale: Double = 0.75

    // Reference prototype (1.0x) phase boundaries in milliseconds.
    static let basePressEndMs: Double = 36.0
    static let baseHitMs: Double = 36.0
    static let baseCurtainEndMs: Double = 102.0
    static let baseReboundEndMs: Double = 265.0
    static let baseReduceMotionConfirmMs: Double = 18.0
    static let baseResultDetentMs: Double = 42.0
    static let baseCancelReleaseMs: Double = 60.0

    // Real-time (0.75x) phase boundaries in milliseconds.
    static let pressEndMs: Double = basePressEndMs / speedScale               // 48.0 ms
    static let hitMs: Double = baseHitMs / speedScale                         // 48.0 ms
    static let curtainEndMs: Double = baseCurtainEndMs / speedScale           // 136.0 ms
    static let curtainDurationMs: Double = (baseCurtainEndMs - baseHitMs) / speedScale // 88.0 ms
    static let reboundEndMs: Double = baseReboundEndMs / speedScale           // 353.333... ms
    static let reboundDurationMs: Double = (baseReboundEndMs - baseCurtainEndMs) / speedScale // 217.333... ms
    static let totalDurationMs: Double = reboundEndMs                         // 353.333... ms
    static let reduceMotionConfirmMs: Double = baseReduceMotionConfirmMs / speedScale // 24.0 ms
    static let resultDetentMs: Double = baseResultDetentMs / speedScale       // 56.0 ms
    static let cancelReleaseMs: Double = baseCancelReleaseMs / speedScale     // 80.0 ms

    // Underdamped 2nd-order analytical spring (evaluated in prototype time so milestones scale cleanly by 1 / 0.75):
    // +0 ms   (136.0 ms real): scale 0.875, dy +3.00 pt
    // +82.7ms (218.7 ms real): scale 1.022, dy -0.60 pt
    // +157.3ms(293.3 ms real): scale 0.996, dy +0.09 pt
    // +217.3ms(353.3 ms real): scale 1.000, dy  0.00 pt
    static let springW0: Double = 57.9
    static let springZeta: Double = 0.484
    static let springWd: Double = springW0 * sqrt(1.0 - springZeta * springZeta)

    static func clamp(_ value: Double, _ lower: Double, _ upper: Double) -> Double {
        min(max(value, lower), upper)
    }

    static func lerp(_ a: Double, _ b: Double, _ t: Double) -> Double {
        a + (b - a) * t
    }

    /// Exact cubic-bezier(p1x, p1y, p2x, p2y) solver matching CSS / prototype easing.
    static func cubicBezier(_ p1x: Double, _ p1y: Double, _ p2x: Double, _ p2y: Double, x: Double) -> Double {
        let u = clamp(x, 0.0, 1.0)
        if u == 0.0 || u == 1.0 { return u }
        let cx = 3.0 * p1x
        let bx = 3.0 * (p2x - p1x) - cx
        let ax = 1.0 - cx - bx
        let cy = 3.0 * p1y
        let by = 3.0 * (p2y - p1y) - cy
        let ay = 1.0 - cy - by
        var t = u
        for _ in 0..<6 {
            let xt = ((ax * t + bx) * t + cx) * t - u
            let dxt = (3.0 * ax * t + 2.0 * bx) * t + cx
            if abs(xt) < 1e-5 || abs(dxt) < 1e-5 { break }
            t = clamp(t - xt / dxt, 0.0, 1.0)
        }
        return ((ay * t + by) * t + cy) * t
    }

    /// Normalized underdamped displacement x(tau), where x(0) = 1 and x -> 0.
    static func springDisplacement(prototypeSeconds tauSec: Double) -> Double {
        guard tauSec > 0 else { return 1.0 }
        let decay = exp(-springZeta * springW0 * tauSec)
        return decay * (cos(springWd * tauSec) + ((springZeta * springW0) / springWd) * sin(springWd * tauSec))
    }

    /// Pure deterministic frame evaluator for the shutter button, curtain, reticle, pointer, and readout.
    static func evaluate(
        elapsedMs rawElapsedMs: Double,
        reduceMotion: Bool,
        isMetering: Bool,
        isFrozen: Bool,
        resultDetentElapsedMs: Double? = nil
    ) -> ShutterFrame {
        let keepVermilion = isMetering || isFrozen

        // Apply optional slow-result arrival micro-detent (skipped in Reduce Motion).
        func withResultDetent(_ base: ShutterFrame) -> ShutterFrame {
            guard !reduceMotion, let detentMs = resultDetentElapsedMs, detentMs >= 0, detentMs < resultDetentMs else {
                return base
            }
            let protoDt = detentMs * speedScale
            let env = clamp(1.0 - protoDt / baseResultDetentMs, 0.0, 1.0)
            let kick: Double
            if protoDt < 16.0 {
                kick = 1.5 * sin((protoDt / 16.0) * (.pi / 2.0))
            } else {
                kick = 1.5 * pow(clamp(1.0 - (protoDt - 16.0) / 26.0, 0.0, 1.0), 2.0)
            }
            var updated = base
            updated.pointerKick = max(updated.pointerKick, kick)
            updated.readoutBright = max(updated.readoutBright, env)
            updated.readoutShift = max(updated.readoutShift, 0.5 * env)
            return updated
        }

        if reduceMotion {
            let t = clamp(rawElapsedMs, 0.0, reduceMotionConfirmMs)
            if rawElapsedMs > 0 && rawElapsedMs < reduceMotionConfirmMs {
                let u = clamp(t / reduceMotionConfirmMs, 0.0, 1.0)
                return ShutterFrame(
                    elapsedMs: t,
                    phase: .reduceMotionConfirm,
                    scale: 1.0,
                    translateY: 0.0,
                    rimTopAlpha: 0.20,
                    specularCenterY: 0.36,
                    shadowY: 1.5,
                    shadowRadius: 2.5,
                    recessShadowAlpha: 0.55,
                    ringWidth: 1.5,
                    ringVermilionMix: 1.0,
                    spotSize: 46.0,
                    spotVermilionMix: 1.0 - u * 0.4,
                    spotWarmMix: 0.0,
                    frontBottom: 0.0,
                    rearTop: 0.0,
                    curtainCoverage: 0.0,
                    curtainOpacity: 0.0,
                    frontBladeAlpha: 0.0,
                    rearBladeAlpha: 0.0,
                    railAlpha: 0.0,
                    afterglowAlpha: 0.06 * (1.0 - u),
                    framePulseAlpha: 0.45 * (1.0 - u),
                    pointerKick: 0.0,
                    readoutBright: 0.65 * (1.0 - u),
                    readoutShift: 0.0,
                    showPlayIcon: isFrozen
                )
            }
            return ShutterFrame.resting(isMetering: isMetering, isFrozen: isFrozen)
        }

        if rawElapsedMs <= 0.0 || rawElapsedMs >= totalDurationMs {
            return withResultDetent(ShutterFrame.resting(isMetering: isMetering, isFrozen: isFrozen))
        }

        let tReal = clamp(rawElapsedMs, 0.0, totalDurationMs)
        let tProto = tReal * speedScale

        // Phase 1: Press down (0 -> 48 ms real; 0 -> 36 ms proto)
        if tProto < basePressEndMs {
            let u = clamp(tProto / basePressEndMs, 0.0, 1.0)
            let e = cubicBezier(0.22, 1.0, 0.36, 1.0, x: u)
            return withResultDetent(ShutterFrame(
                elapsedMs: tReal,
                phase: .press,
                scale: lerp(1.0, 0.915, e),
                translateY: lerp(0.0, 2.0, e),
                rimTopAlpha: lerp(0.20, 0.10, e),
                specularCenterY: lerp(0.36, 0.385, e),
                shadowY: lerp(1.5, 0.6, e),
                shadowRadius: lerp(2.5, 1.2, e),
                recessShadowAlpha: lerp(0.55, 0.92, e),
                ringWidth: lerp(1.0, 1.5, e),
                ringVermilionMix: lerp(0.0, 0.68, e),
                spotSize: lerp(46.0, 43.0, e),
                spotVermilionMix: 0.0,
                spotWarmMix: e,
                frontBottom: 0.0,
                rearTop: 0.0,
                curtainCoverage: 0.0,
                curtainOpacity: 0.0,
                frontBladeAlpha: 0.0,
                rearBladeAlpha: 0.0,
                railAlpha: lerp(0.0, 0.18, e),
                afterglowAlpha: 0.0,
                framePulseAlpha: 0.0,
                pointerKick: 0.0,
                readoutBright: 0.0,
                readoutShift: 0.0,
                showPlayIcon: false
            ))
        }

        // Phase 2: Hit & Vertical Dual Focal-Plane Curtain (48 -> 136 ms real; 36 -> 102 ms proto)
        if tProto < baseCurtainEndMs {
            let dt = tProto - baseHitMs // 0 ..< 66 ms proto
            let uHit = clamp(dt / 22.0, 0.0, 1.0)
            let eHit = 1.0 - pow(1.0 - uHit, 3.0)
            let scale = lerp(0.915, 0.875, eHit)
            let translateY = lerp(2.0, 3.0, eHit)

            // Front curtain sweeps top-to-bottom 0 -> 26 ms proto (0 -> 34.67 ms real).
            let uFront = clamp(dt / 26.0, 0.0, 1.0)
            let frontBottom = 1.0 - pow(1.0 - uFront, 1.6)

            // Rear curtain opens top-to-bottom 28 -> 66 ms proto (37.33 -> 88.0 ms real).
            let uRear = clamp((dt - 28.0) / 38.0, 0.0, 1.0)
            let rearTop = uRear <= 0.0 ? 0.0 : pow(uRear, 1.55)

            let curtainCoverage = max(0.0, frontBottom - rearTop)

            // Peak matte graphite opacity 0.88 across 22..40 ms proto (18 ms proto = 24 ms real closure).
            var curtainOpacity: Double
            if dt < 22.0 {
                curtainOpacity = lerp(0.32, 0.88, clamp(dt / 14.0, 0.0, 1.0))
            } else if dt <= 40.0 {
                curtainOpacity = 0.88
            } else {
                curtainOpacity = lerp(0.88, 0.28, clamp((dt - 40.0) / 26.0, 0.0, 1.0))
            }
            if curtainCoverage <= 0.002 { curtainOpacity = 0.0 }

            let frontBladeAlpha: Double
            if frontBottom < 0.995 && frontBottom > 0.01 {
                frontBladeAlpha = 1.0
            } else if dt >= 22.0 && dt < 34.0 {
                frontBladeAlpha = lerp(1.0, 0.0, (dt - 22.0) / 12.0)
            } else {
                frontBladeAlpha = 0.0
            }
            let rearBladeAlpha: Double = (rearTop > 0.008 && rearTop < 0.99) ? 1.0 : 0.0

            let railAlpha = dt < 44.0
                ? lerp(0.85, 0.72, dt / 44.0)
                : lerp(0.72, 0.0, (dt - 44.0) / 22.0)

            // Restrained warm-ivory optical afterglow (38..66 ms proto = 28 ms proto / 37.33 ms real).
            let uGlow = clamp((dt - 38.0) / 28.0, 0.0, 1.0)
            let afterglowAlpha = dt >= 38.0 ? 0.08 * (1.0 - uGlow) * (1.0 - uGlow) : 0.0

            let framePulseAlpha = dt >= 34.0
                ? 0.55 * (1.0 - clamp((dt - 34.0) / 32.0, 0.0, 1.0))
                : lerp(0.35, 0.55, clamp(dt / 16.0, 0.0, 1.0))

            let spotFlash = 1.0 - clamp(dt / 44.0, 0.0, 1.0)

            let pointerKick: Double
            if dt < 16.0 {
                pointerKick = 1.5 * sin((dt / 16.0) * (.pi / 2.0))
            } else if dt < 56.0 {
                pointerKick = 1.5 * pow(1.0 - (dt - 16.0) / 40.0, 2.0)
            } else {
                pointerKick = 0.0
            }

            let readoutEnv = dt < 42.0 ? 1.0 - dt / 42.0 : 0.0

            return withResultDetent(ShutterFrame(
                elapsedMs: tReal,
                phase: .hit,
                scale: scale,
                translateY: translateY,
                rimTopAlpha: lerp(0.10, 0.08, eHit),
                specularCenterY: lerp(0.385, 0.392, eHit),
                shadowY: lerp(0.6, 0.3, eHit),
                shadowRadius: lerp(1.2, 0.8, eHit),
                recessShadowAlpha: 0.96,
                ringWidth: 1.5,
                ringVermilionMix: 1.0,
                spotSize: 43.0,
                spotVermilionMix: spotFlash,
                spotWarmMix: 0.0,
                frontBottom: frontBottom,
                rearTop: rearTop,
                curtainCoverage: curtainCoverage,
                curtainOpacity: curtainOpacity,
                frontBladeAlpha: frontBladeAlpha,
                rearBladeAlpha: rearBladeAlpha,
                railAlpha: railAlpha,
                afterglowAlpha: afterglowAlpha,
                framePulseAlpha: framePulseAlpha,
                pointerKick: pointerKick,
                readoutBright: readoutEnv,
                readoutShift: 0.5 * readoutEnv,
                showPlayIcon: false
            ))
        }

        // Phase 3: Underdamped Spring Rebound (136 -> 353.33 ms real; 102 -> 265 ms proto)
        let tauProtoMs = tProto - baseCurtainEndMs
        let x = springDisplacement(prototypeSeconds: tauProtoMs / 1000.0)
        let uReb = clamp(tauProtoMs / (baseReboundEndMs - baseCurtainEndMs), 0.0, 1.0)
        let uSpot = clamp(tauProtoMs / 140.0, 0.0, 1.0)
        let eSpot = 1.0 - pow(1.0 - uSpot, 2.6)

        let scale = 1.0 - 0.125 * x
        let translateY = x >= 0.0 ? 3.0 * x : 3.4 * x

        let ringProgress = clamp(tauProtoMs / 138.0, 0.0, 1.0)
        let ringWidth = keepVermilion ? 1.5 : lerp(1.5, 1.0, ringProgress)
        let ringVermilionMix = keepVermilion ? 1.0 : lerp(1.0, 0.0, ringProgress)

        return withResultDetent(ShutterFrame(
            elapsedMs: tReal,
            phase: .rebound,
            scale: scale,
            translateY: translateY,
            rimTopAlpha: lerp(0.08, 0.20, uReb),
            specularCenterY: lerp(0.392, 0.36, uReb),
            shadowY: lerp(0.3, 1.5, uReb),
            shadowRadius: lerp(0.8, 2.5, uReb),
            recessShadowAlpha: lerp(0.96, 0.55, uReb),
            ringWidth: ringWidth,
            ringVermilionMix: ringVermilionMix,
            spotSize: lerp(43.0, 46.0, eSpot),
            spotVermilionMix: isMetering ? ringProgress : 0.0,
            spotWarmMix: 0.0,
            frontBottom: 0.0,
            rearTop: 0.0,
            curtainCoverage: 0.0,
            curtainOpacity: 0.0,
            frontBladeAlpha: 0.0,
            rearBladeAlpha: 0.0,
            railAlpha: 0.0,
            afterglowAlpha: 0.0,
            framePulseAlpha: 0.0,
            pointerKick: 0.0,
            readoutBright: 0.0,
            readoutShift: 0.0,
            showPlayIcon: isFrozen && tauProtoMs > 30.0
        ))
    }

    /// Evaluates a smooth release from a pre-hit failure (aborts the curtain sweep cleanly).
    static func evaluateEarlyRelease(
        fromPressedElapsedMs startMs: Double,
        releaseElapsedMs: Double,
        reduceMotion: Bool
    ) -> ShutterFrame {
        if reduceMotion || releaseElapsedMs >= cancelReleaseMs {
            return ShutterFrame.resting(isMetering: false, isFrozen: false)
        }
        let u = clamp(releaseElapsedMs / cancelReleaseMs, 0.0, 1.0)
        let e = 1.0 - pow(1.0 - u, 2.4)
        let startFrame = evaluate(elapsedMs: min(startMs, pressEndMs - 0.1), reduceMotion: false, isMetering: false, isFrozen: false)
        return ShutterFrame(
            elapsedMs: 0.0,
            phase: .rebound,
            scale: lerp(startFrame.scale, 1.0, e),
            translateY: lerp(startFrame.translateY, 0.0, e),
            rimTopAlpha: lerp(startFrame.rimTopAlpha, 0.20, e),
            specularCenterY: lerp(startFrame.specularCenterY, 0.36, e),
            shadowY: lerp(startFrame.shadowY, 1.5, e),
            shadowRadius: lerp(startFrame.shadowRadius, 2.5, e),
            recessShadowAlpha: lerp(startFrame.recessShadowAlpha, 0.55, e),
            ringWidth: lerp(startFrame.ringWidth, 1.0, e),
            ringVermilionMix: lerp(startFrame.ringVermilionMix, 0.0, e),
            spotSize: lerp(startFrame.spotSize, 46.0, e),
            spotVermilionMix: 0.0,
            spotWarmMix: lerp(startFrame.spotWarmMix, 0.0, e),
            frontBottom: 0.0,
            rearTop: 0.0,
            curtainCoverage: 0.0,
            curtainOpacity: 0.0,
            frontBladeAlpha: 0.0,
            rearBladeAlpha: 0.0,
            railAlpha: lerp(startFrame.railAlpha, 0.0, e),
            afterglowAlpha: 0.0,
            framePulseAlpha: 0.0,
            pointerKick: 0.0,
            readoutBright: 0.0,
            readoutShift: 0.0,
            showPlayIcon: false
        )
    }
}

// MARK: - Shutter Phase & Frame

enum ShutterPhase: String, Equatable, Sendable {
    case idle
    case press
    case hit
    case rebound
    case reduceMotionConfirm
    case frozen
}

struct ShutterFrame: Equatable, Sendable {
    var elapsedMs: Double
    var phase: ShutterPhase
    var scale: Double
    var translateY: Double
    var rimTopAlpha: Double
    var specularCenterY: Double
    var shadowY: Double
    var shadowRadius: Double
    var recessShadowAlpha: Double
    var ringWidth: Double
    var ringVermilionMix: Double
    var spotSize: Double
    var spotVermilionMix: Double
    var spotWarmMix: Double
    var frontBottom: Double
    var rearTop: Double
    var curtainCoverage: Double
    var curtainOpacity: Double
    var frontBladeAlpha: Double
    var rearBladeAlpha: Double
    var railAlpha: Double
    var afterglowAlpha: Double
    var framePulseAlpha: Double
    var pointerKick: Double
    var readoutBright: Double
    var readoutShift: Double
    var showPlayIcon: Bool

    static func resting(isMetering: Bool, isFrozen: Bool) -> ShutterFrame {
        let active = isMetering || isFrozen
        return ShutterFrame(
            elapsedMs: 0.0,
            phase: isFrozen ? .frozen : .idle,
            scale: 1.0,
            translateY: 0.0,
            rimTopAlpha: 0.20,
            specularCenterY: 0.36,
            shadowY: 1.5,
            shadowRadius: 2.5,
            recessShadowAlpha: 0.55,
            ringWidth: active ? 1.5 : 1.0,
            ringVermilionMix: active ? 1.0 : 0.0,
            spotSize: 46.0,
            spotVermilionMix: isMetering ? 1.0 : 0.0,
            spotWarmMix: 0.0,
            frontBottom: 0.0,
            rearTop: 0.0,
            curtainCoverage: 0.0,
            curtainOpacity: 0.0,
            frontBladeAlpha: 0.0,
            rearBladeAlpha: 0.0,
            railAlpha: 0.0,
            afterglowAlpha: 0.0,
            framePulseAlpha: 0.0,
            pointerKick: 0.0,
            readoutBright: 0.0,
            readoutShift: 0.0,
            showPlayIcon: isFrozen
        )
    }
}

// MARK: - Shutter Lifecycle & Overlap Coordinator

/// Pure deterministic state machine governing overlap between the 0.75x shutter motion
/// and real asynchronous exposure measurement/calculation.
///
/// Guarantees:
/// 1. Single valid shutter event starts motion + real measurement at the exact same instant (0 ms lag).
/// 2. Fast measurements commit immediately without waiting for animation completion.
/// 3. Slow measurements keep the active ring / slow-metering indicator after the 353 ms motion settles.
/// 4. Duplicate triggers while measuring or animating are synchronously rejected.
/// 5. Cancelled or superseded shots reject late/stale results via monotonic tokens.
/// 6. Early failures (< 48 ms) abort the curtain sweep and smoothly recover to idle.
struct ShutterCoordinator: Equatable, Sendable {
    enum MotionKind: Equatable, Sendable {
        case idle
        case cycle(token: UInt64, startedAt: TimeInterval, reduceMotion: Bool)
        case earlyRelease(fromElapsedMs: Double, startedAt: TimeInterval, reduceMotion: Bool)
    }

    enum CompletionOutcome: Equatable, Sendable {
        case committed(elapsedMs: Double, animationStillRunning: Bool, triggeredSlowDetent: Bool)
        case failed(elapsedMs: Double, abortedBeforeHit: Bool)
        case ignoredStale
    }

    struct TimingRecord: Equatable, Sendable {
        let token: UInt64
        let triggeredAt: TimeInterval
        var measurementStartedAt: TimeInterval
        var completedAt: TimeInterval?
        var committedAt: TimeInterval?
        var reduceMotion: Bool
        var outcome: String
    }

    private(set) var nextToken: UInt64 = 0
    private(set) var activeMeasurementToken: UInt64?
    private(set) var motion: MotionKind = .idle
    private(set) var isFrozen: Bool = false
    private(set) var resultDetentStartedAt: TimeInterval?
    private(set) var lastTiming: TimingRecord?

    var isMeasuring: Bool { activeMeasurementToken != nil }

    func isAnimating(at now: TimeInterval) -> Bool {
        switch motion {
        case .idle:
            return false
        case .cycle(_, let startedAt, let reduceMotion):
            let durationSec = (reduceMotion ? ShutterMotionSpec.reduceMotionConfirmMs : ShutterMotionSpec.totalDurationMs) / 1000.0
            return (now - startedAt) < durationSec
        case .earlyRelease(_, let startedAt, let reduceMotion):
            if reduceMotion { return false }
            return (now - startedAt) < (ShutterMotionSpec.cancelReleaseMs / 1000.0)
        }
    }

    func needsDisplayFrames(at now: TimeInterval) -> Bool {
        if isAnimating(at: now) { return true }
        if let detentStart = resultDetentStartedAt,
           (now - detentStart) < (ShutterMotionSpec.resultDetentMs / 1000.0) {
            return true
        }
        return false
    }

    /// Show the "正在测光…" banner only when a real measurement outlasts the shutter motion.
    func shouldShowSlowMeteringBanner(at now: TimeInterval, cameraIsMetering: Bool) -> Bool {
        guard cameraIsMetering || isMeasuring else { return false }
        return !isAnimating(at: now)
    }

    func canAcceptShutterTrigger(at now: TimeInterval, cameraReady: Bool, historySaving: Bool, inSpotMode: Bool) -> Bool {
        guard inSpotMode, cameraReady, !historySaving, !isFrozen else { return false }
        guard activeMeasurementToken == nil else { return false }
        return !isAnimating(at: now)
    }

    func canResumeFromFrozen(at now: TimeInterval, historySaving: Bool, cameraIsMetering: Bool) -> Bool {
        guard isFrozen, !historySaving, !cameraIsMetering, activeMeasurementToken == nil else { return false }
        return !isAnimating(at: now)
    }

    /// Atomically starts both the 0.75x shutter motion and the real measurement token.
    /// Returns nil when the trigger must be ignored (duplicate, ineligible, or already frozen).
    mutating func beginShot(
        at now: TimeInterval,
        cameraReady: Bool,
        historySaving: Bool,
        inSpotMode: Bool,
        reduceMotion: Bool
    ) -> UInt64? {
        guard canAcceptShutterTrigger(at: now, cameraReady: cameraReady, historySaving: historySaving, inSpotMode: inSpotMode) else {
            return nil
        }
        nextToken &+= 1
        let token = nextToken
        activeMeasurementToken = token
        motion = .cycle(token: token, startedAt: now, reduceMotion: reduceMotion)
        resultDetentStartedAt = nil
        lastTiming = TimingRecord(
            token: token,
            triggeredAt: now,
            measurementStartedAt: now,
            completedAt: nil,
            committedAt: nil,
            reduceMotion: reduceMotion,
            outcome: "inFlight"
        )
        return token
    }

    /// Commits a real measurement completion immediately without waiting for animation completion.
    mutating func completeMeasurement(
        token: UInt64,
        at now: TimeInterval,
        succeeded: Bool,
        frozeFrame: Bool
    ) -> CompletionOutcome {
        guard activeMeasurementToken == token else { return .ignoredStale }
        activeMeasurementToken = nil

        let stillAnimating = isAnimating(at: now)
        let elapsedMs: Double
        if let record = lastTiming, record.token == token {
            elapsedMs = max(0.0, (now - record.triggeredAt) * 1000.0)
        } else {
            elapsedMs = 0.0
        }

        if succeeded {
            isFrozen = frozeFrame
            let shotReduceMotion = lastTiming?.token == token ? (lastTiming?.reduceMotion ?? false) : false
            let triggeredDetent = !stillAnimating && !shotReduceMotion
            if triggeredDetent {
                resultDetentStartedAt = now
            }
            if var record = lastTiming, record.token == token {
                record.completedAt = now
                record.committedAt = now
                record.outcome = stillAnimating ? "committed_fast" : "committed_slow"
                lastTiming = record
            }
            return .committed(
                elapsedMs: elapsedMs,
                animationStillRunning: stillAnimating,
                triggeredSlowDetent: triggeredDetent
            )
        } else {
            isFrozen = false
            var abortedBeforeHit = false
            if case .cycle(let cycleToken, let startedAt, let reduceMotion) = motion, cycleToken == token {
                let currentMs = max(0.0, (now - startedAt) * 1000.0)
                if !reduceMotion && currentMs < ShutterMotionSpec.hitMs {
                    motion = .earlyRelease(fromElapsedMs: currentMs, startedAt: now, reduceMotion: reduceMotion)
                    abortedBeforeHit = true
                } else if reduceMotion || currentMs >= ShutterMotionSpec.totalDurationMs {
                    motion = .idle
                }
            }
            if var record = lastTiming, record.token == token {
                record.completedAt = now
                record.outcome = abortedBeforeHit ? "failed_pre_hit" : "failed"
                lastTiming = record
            }
            return .failed(elapsedMs: elapsedMs, abortedBeforeHit: abortedBeforeHit)
        }
    }

    /// Cancels any active measurement and resets the shutter motion cleanly so stale results cannot commit.
    mutating func cancel(at now: TimeInterval, clearFrozen: Bool = false) {
        if let token = activeMeasurementToken, var record = lastTiming, record.token == token {
            record.completedAt = now
            record.outcome = "cancelled"
            lastTiming = record
        }
        nextToken &+= 1
        activeMeasurementToken = nil
        motion = .idle
        resultDetentStartedAt = nil
        if clearFrozen {
            isFrozen = false
        }
    }

    /// Resumes live viewfinder from a frozen spot frame.
    mutating func resumeFromFrozen(at now: TimeInterval, historySaving: Bool, cameraIsMetering: Bool) -> Bool {
        guard canResumeFromFrozen(at: now, historySaving: historySaving, cameraIsMetering: cameraIsMetering) else {
            return false
        }
        isFrozen = false
        motion = .idle
        resultDetentStartedAt = nil
        return true
    }

    /// Synchronizes external frozen state (e.g. reset button or mode switch restoring prior spot state).
    mutating func syncExternalFrozen(_ frozen: Bool) {
        isFrozen = frozen
    }

    /// Advances expired animations to `.idle` once their duration has elapsed.
    mutating func settleIfExpired(at now: TimeInterval) {
        if !isAnimating(at: now) {
            motion = .idle
        }
        if let detentStart = resultDetentStartedAt,
           (now - detentStart) >= (ShutterMotionSpec.resultDetentMs / 1000.0) {
            resultDetentStartedAt = nil
        }
    }

    /// Evaluates the visual frame at monotonic timestamp `now`.
    func frame(at now: TimeInterval, cameraIsMetering: Bool, reduceMotion: Bool) -> ShutterFrame {
        let metering = cameraIsMetering || isMeasuring
        let detentMs = resultDetentStartedAt.map { max(0.0, (now - $0) * 1000.0) }

        switch motion {
        case .idle:
            return ShutterMotionSpec.evaluate(
                elapsedMs: 0.0,
                reduceMotion: reduceMotion,
                isMetering: metering,
                isFrozen: isFrozen,
                resultDetentElapsedMs: detentMs
            )
        case .cycle(_, let startedAt, let cycleReduceMotion):
            let elapsedMs = max(0.0, (now - startedAt) * 1000.0)
            return ShutterMotionSpec.evaluate(
                elapsedMs: elapsedMs,
                reduceMotion: cycleReduceMotion || reduceMotion,
                isMetering: metering,
                isFrozen: isFrozen,
                resultDetentElapsedMs: detentMs
            )
        case .earlyRelease(let fromElapsedMs, let startedAt, let cycleReduceMotion):
            let releaseMs = max(0.0, (now - startedAt) * 1000.0)
            return ShutterMotionSpec.evaluateEarlyRelease(
                fromPressedElapsedMs: fromElapsedMs,
                releaseElapsedMs: releaseMs,
                reduceMotion: cycleReduceMotion || reduceMotion
            )
        }
    }
}
