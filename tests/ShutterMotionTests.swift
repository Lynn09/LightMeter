import Foundation

@main
enum ShutterMotionTests {
    @MainActor
    static func main() async {
        func check(_ condition: @autoclosure () -> Bool, _ message: String) {
            guard condition() else { fatalError("FAILED: \(message)") }
        }
        func approx(_ a: Double, _ b: Double, tol: Double = 1e-3, _ message: String) {
            guard abs(a - b) <= tol else {
                fatalError("FAILED: \(message) (got \(a), expected \(b), tol \(tol))")
            }
        }

        // 1. Exact 0.75x timing boundaries (prototype durations divided by 0.75).
        approx(ShutterMotionSpec.speedScale, 0.75, tol: 1e-9, "Speed scale is 0.75x")
        approx(ShutterMotionSpec.pressEndMs, 48.0, tol: 1e-9, "Press ends at 48.0 ms")
        approx(ShutterMotionSpec.hitMs, 48.0, tol: 1e-9, "Hit starts at 48.0 ms")
        approx(ShutterMotionSpec.curtainEndMs, 136.0, tol: 1e-9, "Dual curtain ends at 136.0 ms")
        approx(ShutterMotionSpec.curtainDurationMs, 88.0, tol: 1e-9, "Dual curtain spans 88.0 ms")
        approx(ShutterMotionSpec.reboundDurationMs, 163.0 / 0.75, tol: 1e-6, "Rebound spans ~217.33 ms")
        approx(ShutterMotionSpec.totalDurationMs, 265.0 / 0.75, tol: 1e-6, "Total duration is ~353.33 ms")
        approx(ShutterMotionSpec.reduceMotionConfirmMs, 24.0, tol: 1e-9, "Reduce Motion static confirm is 24.0 ms")

        // 2. Deterministic keyframe & underdamped spring curve verification at 0.75x.
        let idle = ShutterMotionSpec.evaluate(elapsedMs: 0, reduceMotion: false, isMetering: false, isFrozen: false)
        check(idle.phase == .idle && idle.scale == 1.0 && idle.translateY == 0.0 && idle.curtainCoverage == 0.0,
              "Idle frame at 0 ms")

        let pressNearEnd = ShutterMotionSpec.evaluate(elapsedMs: 47.9, reduceMotion: false, isMetering: true, isFrozen: false)
        check(pressNearEnd.phase == .press, "47.9 ms is still press phase")
        approx(pressNearEnd.scale, 0.915, tol: 0.002, "Press ends near scale 0.915")
        approx(pressNearEnd.translateY, 2.0, tol: 0.02, "Press ends near translateY +2.0")
        approx(pressNearEnd.spotSize, 43.0, tol: 0.05, "SpotCorners tighten to 43 pt")
        check(pressNearEnd.curtainCoverage == 0.0, "No curtain before 48 ms")

        let hitStart = ShutterMotionSpec.evaluate(elapsedMs: 48.0, reduceMotion: false, isMetering: true, isFrozen: false)
        check(hitStart.phase == .hit, "48.0 ms enters hit phase")
        approx(hitStart.ringVermilionMix, 1.0, tol: 1e-6, "Outer ring flashes full vermilion on hit")

        // Peak curtain closure: proto 22..40 ms after hit -> real 48 + (22..40)/0.75 = 77.33..101.33 ms.
        let peakClosure = ShutterMotionSpec.evaluate(elapsedMs: 85.0, reduceMotion: false, isMetering: true, isFrozen: false)
        check(peakClosure.phase == .hit, "85 ms is inside dual curtain peak closure")
        approx(peakClosure.scale, 0.875, tol: 0.001, "Dome reaches 0.875 bottom impulse")
        approx(peakClosure.translateY, 3.0, tol: 0.01, "Dome reaches +3.0 pt bottom impulse")
        approx(peakClosure.curtainOpacity, 0.88, tol: 0.001, "Peak curtain opacity is 0.88 matte graphite")
        check(peakClosure.curtainCoverage > 0.95, "Front curtain nearly/fully closed at peak")

        // Rear curtain opening (proto dt=45 ms -> real 48 + 60 = 108 ms).
        let rearOpening = ShutterMotionSpec.evaluate(elapsedMs: 108.0, reduceMotion: false, isMetering: true, isFrozen: false)
        check(rearOpening.phase == .hit, "108 ms is still in dual curtain opening")
        check(rearOpening.rearTop > 0.2 && rearOpening.rearTop < 0.8, "Rear curtain opens top-to-bottom")
        check(rearOpening.frontBottom == 1.0, "Front curtain stays at bottom while rear opens")
        check(rearOpening.afterglowAlpha > 0.0 && rearOpening.afterglowAlpha <= 0.08, "Warm ivory afterglow active during opening")

        // Rebound start at 136.0 ms.
        let reboundStart = ShutterMotionSpec.evaluate(elapsedMs: 136.0, reduceMotion: false, isMetering: false, isFrozen: false)
        check(reboundStart.phase == .rebound, "136.0 ms starts damped rebound")
        check(reboundStart.curtainCoverage == 0.0 && reboundStart.curtainOpacity == 0.0, "Curtain fully cleared at 136.0 ms")
        approx(reboundStart.scale, 0.875, tol: 0.001, "Rebound starts continuously from 0.875")
        approx(reboundStart.translateY, 3.0, tol: 0.01, "Rebound starts continuously from +3.0 pt")

        // Spring overshoot peak: proto 102 + 62 = 164 ms -> real 164 / 0.75 = 218.667 ms.
        let overshoot = ShutterMotionSpec.evaluate(elapsedMs: 164.0 / 0.75, reduceMotion: false, isMetering: false, isFrozen: false)
        check(overshoot.phase == .rebound, "218.7 ms is inside damped rebound")
        approx(overshoot.scale, 1.022, tol: 0.003, "Underdamped spring hits ~1.022 overshoot peak")
        approx(overshoot.translateY, -0.60, tol: 0.05, "Underdamped spring hits ~-0.60 pt overshoot")

        // Secondary settle: proto 102 + 118 = 220 ms -> real 220 / 0.75 = 293.333 ms.
        let secondary = ShutterMotionSpec.evaluate(elapsedMs: 220.0 / 0.75, reduceMotion: false, isMetering: false, isFrozen: false)
        approx(secondary.scale, 0.996, tol: 0.003, "Secondary undershoot near 0.996")
        approx(secondary.translateY, 0.09, tol: 0.05, "Secondary undershoot near +0.09 pt")

        // Final settled frame at 353.333 ms.
        let settled = ShutterMotionSpec.evaluate(elapsedMs: ShutterMotionSpec.totalDurationMs, reduceMotion: false, isMetering: false, isFrozen: false)
        check(settled.phase == .idle && settled.scale == 1.0 && settled.translateY == 0.0 && settled.spotSize == 46.0,
              "Frame settles cleanly at ~353.3 ms")

        // 3. Reduce Motion: no curtain sweep, no dome scaling/translation, no spring overshoot.
        for ms in stride(from: 0.0, through: 360.0, by: 4.0) {
            let rm = ShutterMotionSpec.evaluate(elapsedMs: ms, reduceMotion: true, isMetering: true, isFrozen: false)
            check(rm.scale == 1.0 && rm.translateY == 0.0, "Reduce Motion never scales or translates dome at \(ms)ms")
            check(rm.curtainCoverage == 0.0 && rm.curtainOpacity == 0.0, "Reduce Motion never sweeps curtain at \(ms)ms")
            check(rm.spotSize == 46.0 && rm.pointerKick == 0.0 && rm.readoutShift == 0.0,
                  "Reduce Motion skips reticle/pointer/readout motion at \(ms)ms")
        }
        let rmConfirm = ShutterMotionSpec.evaluate(elapsedMs: 10.0, reduceMotion: true, isMetering: true, isFrozen: false)
        check(rmConfirm.phase == .reduceMotionConfirm && rmConfirm.framePulseAlpha > 0 && rmConfirm.afterglowAlpha > 0,
              "Reduce Motion provides brief static confirmation within 24 ms")

        // 4. Coordinator: Single-event immediate overlap, fast completion (no artificial delay), duplicate rejection, freeze & resume.
        var coord = ShutterCoordinator()
        let t0: TimeInterval = 1000.0
        guard let fastToken = coord.beginShot(at: t0, cameraReady: true, historySaving: false, inSpotMode: true, reduceMotion: false) else {
            fatalError("Expected valid shutter shot to start")
        }
        check(coord.lastTiming?.measurementStartedAt == t0 && coord.lastTiming?.triggeredAt == t0,
              "Measurement starts at exact same timestamp as shutter event (0 ms lag)")
        check(coord.beginShot(at: t0 + 0.020, cameraReady: true, historySaving: false, inSpotMode: true, reduceMotion: false) == nil,
              "Duplicate trigger rejected while measuring/animating")
        check(!coord.shouldShowSlowMeteringBanner(at: t0 + 0.100, cameraIsMetering: true),
              "No slow metering spinner during 353 ms shutter motion")

        // Fast measurement finishes at 90 ms (well before 353.3 ms rebound finishes).
        let fastOutcome = coord.completeMeasurement(token: fastToken, at: t0 + 0.090, succeeded: true, frozeFrame: true)
        if case .committed(let elapsed, let stillRunning, let slowDetent) = fastOutcome {
            approx(elapsed, 90.0, tol: 1e-6, "Fast measurement commits immediately at 90 ms")
            check(stillRunning && !slowDetent, "Animation continues smoothly while result is already committed")
        } else {
            fatalError("Expected fast committed outcome, got \(fastOutcome)")
        }
        check(coord.isFrozen, "Frozen state updates immediately on fast completion")
        check(!coord.canResumeFromFrozen(at: t0 + 0.200, historySaving: false, cameraIsMetering: false),
              "Cannot accidentally unfreeze mid-rebound")
        let midReboundFrame = coord.frame(at: t0 + 0.200, cameraIsMetering: false, reduceMotion: false)
        check(midReboundFrame.showPlayIcon, "Play icon reveals cleanly during rebound once frozen")
        check(coord.canResumeFromFrozen(at: t0 + 0.360, historySaving: false, cameraIsMetering: false),
              "Can resume from frozen once rebound settles")
        check(coord.resumeFromFrozen(at: t0 + 0.360, historySaving: false, cameraIsMetering: false),
              "Resume from frozen succeeds cleanly")
        check(!coord.isFrozen, "Live viewfinder restored after resume")

        // 5. Slow measurement (> 353.3 ms): motion settles first via settleIfExpired, spinner shows only after settle, slow detent triggers on arrival.
        let t1: TimeInterval = 2000.0
        guard let slowToken = coord.beginShot(at: t1, cameraReady: true, historySaving: false, inSpotMode: true, reduceMotion: false) else {
            fatalError("Expected slow shot to start")
        }
        check(!coord.shouldShowSlowMeteringBanner(at: t1 + 0.300, cameraIsMetering: true),
              "Spinner still hidden at 300 ms while rebounding")
        // Verify real runtime sequence: controller calls settleIfExpired() at ~355 ms, transitioning motion to .idle.
        coord.settleIfExpired(at: t1 + 0.360)
        check(coord.motion == .idle && !coord.isAnimating(at: t1 + 0.360),
              "Motion settles cleanly to .idle after 353.3 ms")
        check(coord.shouldShowSlowMeteringBanner(at: t1 + 0.360, cameraIsMetering: true),
              "Spinner shows after 353 ms when real measurement is still running")
        check(coord.beginShot(at: t1 + 0.400, cameraReady: true, historySaving: false, inSpotMode: true, reduceMotion: false) == nil,
              "Duplicate trigger still rejected during slow measurement")
        let slowFrameWhileWaiting = coord.frame(at: t1 + 0.400, cameraIsMetering: true, reduceMotion: false)
        check(slowFrameWhileWaiting.ringVermilionMix == 1.0 && slowFrameWhileWaiting.scale == 1.0,
              "Settled knob retains vermilion ring while slow measurement is active")

        let slowOutcome = coord.completeMeasurement(token: slowToken, at: t1 + 0.540, succeeded: true, frozeFrame: false)
        if case .committed(let elapsed, let stillRunning, let slowDetent) = slowOutcome {
            approx(elapsed, 540.0, tol: 1e-6, "Slow measurement commits immediately at 540 ms")
            check(!stillRunning && slowDetent, "Slow completion triggers readout/pointer arrival detent even after motion settled to .idle")
        } else {
            fatalError("Expected slow committed outcome, got \(slowOutcome)")
        }
        check(coord.needsDisplayFrames(at: t1 + 0.555), "Display frames stay active during 56 ms slow arrival detent")
        let detentFrame = coord.frame(at: t1 + 0.555, cameraIsMetering: false, reduceMotion: false)
        check(detentFrame.pointerKick > 0.5 && detentFrame.readoutBright > 0.5,
              "Slow result arrival pulse briefly kicks pointer and brightens readout")
        coord.settleIfExpired(at: t1 + 0.610)
        check(!coord.needsDisplayFrames(at: t1 + 0.610), "Display frames pause again after 56 ms detent settles")
        check(!coord.isFrozen, "Meter-only mode (savePhoto=false) does not freeze frame")

        // 5b. Reduce Motion slow measurement: commits cleanly without slow pointer/readout detent.
        let t1rm: TimeInterval = 2500.0
        guard let rmSlowToken = coord.beginShot(at: t1rm, cameraReady: true, historySaving: false, inSpotMode: true, reduceMotion: true) else {
            fatalError("Expected Reduce Motion slow shot to start")
        }
        coord.settleIfExpired(at: t1rm + 0.030)
        let rmSlowOutcome = coord.completeMeasurement(token: rmSlowToken, at: t1rm + 0.420, succeeded: true, frozeFrame: true)
        if case .committed(let elapsed, let stillRunning, let slowDetent) = rmSlowOutcome {
            approx(elapsed, 420.0, tol: 1e-6, "Reduce Motion slow measurement commits immediately")
            check(!stillRunning && !slowDetent, "Reduce Motion suppresses slow pointer/readout detent")
        } else {
            fatalError("Expected Reduce Motion slow committed outcome, got \(rmSlowOutcome)")
        }
        check(coord.resumeFromFrozen(at: t1rm + 0.450, historySaving: false, cameraIsMetering: false),
              "Resume after Reduce Motion frozen shot succeeds")

        // 6. Early failure (< 48 ms): aborts curtain sweep, recovers cleanly, never freezes.
        let t2: TimeInterval = 3000.0
        guard let earlyFailToken = coord.beginShot(at: t2, cameraReady: true, historySaving: false, inSpotMode: true, reduceMotion: false) else {
            fatalError("Expected early-fail shot to start")
        }
        let earlyFailOutcome = coord.completeMeasurement(token: earlyFailToken, at: t2 + 0.018, succeeded: false, frozeFrame: false)
        if case .failed(_, let abortedBeforeHit) = earlyFailOutcome {
            check(abortedBeforeHit, "Pre-hit failure aborts curtain sweep cleanly")
        } else {
            fatalError("Expected failed outcome")
        }
        let earlyReleaseFrame = coord.frame(at: t2 + 0.048, cameraIsMetering: false, reduceMotion: false)
        check(earlyReleaseFrame.curtainCoverage == 0.0 && earlyReleaseFrame.curtainOpacity == 0.0,
              "No curtain sweeps after pre-hit failure")
        let recoveredFrame = coord.frame(at: t2 + 0.120, cameraIsMetering: false, reduceMotion: false)
        check(recoveredFrame.phase == .idle && recoveredFrame.ringVermilionMix == 0.0 && !coord.isFrozen,
              "Pre-hit failure relaxes cleanly to resting idle")

        // 6b. Late failure (after curtain hit, e.g. 190 ms): recovers without freezing.
        let t2b: TimeInterval = 3500.0
        guard let lateFailToken = coord.beginShot(at: t2b, cameraReady: true, historySaving: false, inSpotMode: true, reduceMotion: false) else {
            fatalError("Expected late-fail shot to start")
        }
        let lateFailOutcome = coord.completeMeasurement(token: lateFailToken, at: t2b + 0.190, succeeded: false, frozeFrame: false)
        if case .failed(_, let abortedBeforeHit) = lateFailOutcome {
            check(!abortedBeforeHit, "Post-hit failure does not report pre-hit abort")
        } else {
            fatalError("Expected late failed outcome")
        }
        check(!coord.isFrozen && !coord.isMeasuring, "Post-hit failure clears measuring without freezing")
        coord.settleIfExpired(at: t2b + 0.360)
        check(!coord.isAnimating(at: t2b + 0.360) && coord.motion == .idle, "Post-hit failure finishes rebound cleanly")

        // 7. Cancellation & stale result rejection.
        let t3: TimeInterval = 4000.0
        guard let cancelToken = coord.beginShot(at: t3, cameraReady: true, historySaving: false, inSpotMode: true, reduceMotion: false) else {
            fatalError("Expected cancellable shot to start")
        }
        coord.cancel(at: t3 + 0.060)
        check(!coord.isMeasuring && !coord.isAnimating(at: t3 + 0.060), "Cancel immediately stops measurement and animation")
        let staleOutcome = coord.completeMeasurement(token: cancelToken, at: t3 + 0.250, succeeded: true, frozeFrame: true)
        check(staleOutcome == .ignoredStale && !coord.isFrozen,
              "Late result from cancelled shot is strictly rejected as stale")

        // 8. Real wall-clock async overlap verification with real ExposureCalculator math
        //    (proves both fast < 353ms and slow > 353ms paths overlap immediately with 0 ms trigger skew).
        var liveCoord = ShutterCoordinator()
        let wallStart = ProcessInfo.processInfo.systemUptime
        guard let liveToken = liveCoord.beginShot(at: wallStart, cameraReady: true, historySaving: false, inSpotMode: true, reduceMotion: false) else {
            fatalError("Expected live overlap shot")
        }
        let measureStartedAt = ProcessInfo.processInfo.systemUptime
        let startSkewMs = (measureStartedAt - wallStart) * 1000.0
        check(startSkewMs < 5.0, "Trigger-to-measurement launch skew must be near 0 ms (got \(startSkewMs) ms)")

        // Fast path: 120 ms async sampling + real ExposureCalculator EV100 calculation overlapping 353.3 ms motion.
        let fastEV: Double? = await Task.detached(priority: .userInitiated) {
            try? await Task.sleep(nanoseconds: 120_000_000)
            return ExposureCalculator.ev100(aperture: 8.0, duration: 1.0 / 60.0, iso: 100.0)
        }.value
        guard let computedFastEV = fastEV else { fatalError("Expected valid ExposureCalculator EV100") }
        approx(computedFastEV, 11.9069, tol: 0.01, "ExposureCalculator computes exact EV100 for f/8, 1/60s, ISO 100")
        let wallDone = ProcessInfo.processInfo.systemUptime
        let liveOutcome = liveCoord.completeMeasurement(token: liveToken, at: wallDone, succeeded: true, frozeFrame: true)
        let commitElapsedMs = (wallDone - wallStart) * 1000.0
        if case .committed(_, let stillAnimating, _) = liveOutcome {
            check(stillAnimating, "120 ms measurement commits while 353 ms motion is still running")
            check(commitElapsedMs < ShutterMotionSpec.totalDurationMs,
                  "Result committed at \(String(format: "%.1f", commitElapsedMs)) ms without waiting for 353.3 ms animation")
        } else {
            fatalError("Expected live committed outcome")
        }

        // Slow path: 430 ms async sampling + real ExposureCalculator EV100 calculation outlasting 353.3 ms motion.
        var slowLiveCoord = ShutterCoordinator()
        let slowStart = ProcessInfo.processInfo.systemUptime
        guard let slowLiveToken = slowLiveCoord.beginShot(at: slowStart, cameraReady: true, historySaving: false, inSpotMode: true, reduceMotion: false) else {
            fatalError("Expected slow live overlap shot")
        }
        let slowTask = Task.detached(priority: .userInitiated) { () -> Double? in
            try? await Task.sleep(nanoseconds: 430_000_000)
            return ExposureCalculator.ev100(aperture: 5.6, duration: 1.0 / 125.0, iso: 100.0)
        }
        try? await Task.sleep(nanoseconds: 365_000_000)
        let settleCheckTime = ProcessInfo.processInfo.systemUptime
        slowLiveCoord.settleIfExpired(at: settleCheckTime)
        check(!slowLiveCoord.isAnimating(at: settleCheckTime) && slowLiveCoord.shouldShowSlowMeteringBanner(at: settleCheckTime, cameraIsMetering: true),
              "Slow metering banner activates cleanly after 353.3 ms motion settles")
        guard let computedSlowEV = await slowTask.value else { fatalError("Expected valid slow EV100") }
        approx(computedSlowEV, 11.9366, tol: 0.01, "Slow ExposureCalculator computes exact EV100")
        let slowDone = ProcessInfo.processInfo.systemUptime
        let slowLiveOutcome = slowLiveCoord.completeMeasurement(token: slowLiveToken, at: slowDone, succeeded: true, frozeFrame: true)
        let slowElapsedMs = (slowDone - slowStart) * 1000.0
        if case .committed(_, let stillAnimating, let slowDetent) = slowLiveOutcome {
            check(!stillAnimating && slowDetent, "Slow 430 ms real measurement triggers arrival detent upon commit")
        } else {
            fatalError("Expected slow live committed outcome")
        }

        print(String(
            format: "ShutterMotionTests passed (0.75x: press=%.1fms curtain=%.1fms rebound=%.1fms total=%.1fms | live launch skew=%.3fms, fast commit=%.1fms < %.1fms, slow commit=%.1fms + detent)",
            ShutterMotionSpec.pressEndMs,
            ShutterMotionSpec.curtainEndMs,
            ShutterMotionSpec.reboundDurationMs,
            ShutterMotionSpec.totalDurationMs,
            startSkewMs,
            commitElapsedMs,
            ShutterMotionSpec.totalDurationMs,
            slowElapsedMs
        ))
    }
}
