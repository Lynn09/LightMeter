import UIKit
import CoreHaptics

/// Mechanical shutter haptic synthesizer with Core Haptics primary path and UIKit fallback.
///
/// Timing matches the 0.75x shutter profile:
/// - 0 ms:   Pre-press resistance transient (intensity 0.32, sharpness 0.48)
/// - 48 ms:  Focal-plane curtain hit transient (0.92, 0.88) + 24 ms continuous impulse (0.28)
/// - 136 ms: Rear curtain open detent transient (0.24, 0.62)
///
/// All calls are non-blocking and degrade safely on devices without Core Haptics (including Simulator).
@MainActor
final class ShutterHaptics {
    private var engine: CHHapticEngine?
    private let supportsCoreHaptics: Bool
    private let lightImpact = UIImpactFeedbackGenerator(style: .light)
    private let rigidImpact = UIImpactFeedbackGenerator(style: .rigid)
    private let notification = UINotificationFeedbackGenerator()

    init() {
        supportsCoreHaptics = CHHapticEngine.capabilitiesForHardware().supportsHaptics
    }

    func prepare() {
        lightImpact.prepare()
        rigidImpact.prepare()
        guard supportsCoreHaptics else { return }
        ensureEngineRunning()
    }

    func playPress() {
        prepare()
        if playTransient(intensity: 0.32, sharpness: 0.48) { return }
        lightImpact.impactOccurred(intensity: 0.38)
    }

    func playHit() {
        if supportsCoreHaptics, let engine = ensureEngineRunning() {
            let transient = CHHapticEvent(
                eventType: .hapticTransient,
                parameters: [
                    CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.92),
                    CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.88)
                ],
                relativeTime: 0
            )
            let closureDuration = (18.0 / ShutterMotionSpec.speedScale) / 1000.0 // 24 ms at 0.75x
            let body = CHHapticEvent(
                eventType: .hapticContinuous,
                parameters: [
                    CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.28),
                    CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.52)
                ],
                relativeTime: 0.004,
                duration: closureDuration
            )
            do {
                let pattern = try CHHapticPattern(events: [transient, body], parameters: [])
                let player = try engine.makePlayer(with: pattern)
                try player.start(atTime: CHHapticTimeImmediate)
                return
            } catch {
                // Fall through to UIKit impact fallback.
            }
        }
        rigidImpact.impactOccurred(intensity: 0.9)
    }

    func playCurtainOpen() {
        if playTransient(intensity: 0.24, sharpness: 0.62) { return }
        lightImpact.impactOccurred(intensity: 0.32)
    }

    func playReduceMotionConfirm() {
        prepare()
        if playTransient(intensity: 0.72, sharpness: 0.80) { return }
        rigidImpact.impactOccurred(intensity: 0.72)
    }

    func playSlowResultCommitted() {
        if playTransient(intensity: 0.36, sharpness: 0.68) { return }
        lightImpact.impactOccurred(intensity: 0.5)
    }

    func playFailure() {
        notification.notificationOccurred(.warning)
    }

    func playResume() {
        lightImpact.prepare()
        if playTransient(intensity: 0.30, sharpness: 0.55) { return }
        lightImpact.impactOccurred(intensity: 0.45)
    }

    func stop() {
        engine?.stop(completionHandler: nil)
    }

    @discardableResult
    private func ensureEngineRunning() -> CHHapticEngine? {
        guard supportsCoreHaptics else { return nil }
        if engine == nil {
            do {
                let created = try CHHapticEngine()
                created.playsHapticsOnly = true
                created.isAutoShutdownEnabled = true
                created.resetHandler = { [weak self] in
                    Task { @MainActor [weak self] in
                        self?.engine = nil
                    }
                }
                created.stoppedHandler = { [weak self] _ in
                    Task { @MainActor [weak self] in
                        self?.engine = nil
                    }
                }
                engine = created
            } catch {
                return nil
            }
        }
        do {
            try engine?.start()
            return engine
        } catch {
            engine = nil
            return nil
        }
    }

    private func playTransient(intensity: Float, sharpness: Float) -> Bool {
        guard supportsCoreHaptics, let engine = ensureEngineRunning() else { return false }
        let event = CHHapticEvent(
            eventType: .hapticTransient,
            parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness)
            ],
            relativeTime: 0
        )
        do {
            let pattern = try CHHapticPattern(events: [event], parameters: [])
            let player = try engine.makePlayer(with: pattern)
            try player.start(atTime: CHHapticTimeImmediate)
            return true
        } catch {
            return false
        }
    }
}
