import SwiftUI

enum MeterStyle {
    /// Deep Graphite #1B1C1E
    static let body = Color(red: 0.106, green: 0.110, blue: 0.118)
    /// Warm Ivory #EFECE2 — primary text and marks.
    static let paper = Color(red: 0.937, green: 0.925, blue: 0.886)
    /// Warm Paper #F3EFE6 — emphasised readouts and selected labels.
    static let paperWhite = Color(red: 0.953, green: 0.937, blue: 0.902)
    /// Dial Vermilion #E04624 — only for fine selection marks and pointers, never body text.
    static let vermilion = Color(red: 0.878, green: 0.275, blue: 0.141)
    /// Highlight semantic (zebra, brightest zone, warnings). Kept distinct from the accent.
    static let amber = Color(red: 0.871, green: 0.71, blue: 0.478)
    /// Muted Stone #8A8984 — secondary text, ≥4.5:1 on Deep Graphite.
    static let secondary = Color(red: 0.541, green: 0.537, blue: 0.518)
    static let line = Color(red: 0.224, green: 0.227, blue: 0.239)
    /// Shadow semantic (darkest zone).
    static let shadow = Color(red: 0.644, green: 0.796, blue: 0.816)
    static let glass = Color.black.opacity(0.58)
    static let inset: CGFloat = 16
    static let gap: CGFloat = 8
    static let target: CGFloat = 44
    static let corner: CGFloat = 5
    static let readout = Font.system(size: 32, weight: .medium).monospacedDigit()
    static let label = Font.caption.weight(.medium)
    static let settle = Animation.easeOut(duration: 0.24)
}

struct MeterRule: View {
    var body: some View {
        Rectangle().fill(MeterStyle.line).frame(height: 1)
            .accessibilityHidden(true)
    }
}

/// Matte dark, slightly domed metal shutter hub with milled housing recess and fine outer ring.
/// Supports both static `active` state and real-time `ShutterFrame` physics evaluation.
struct ShutterKnob: View {
    let frame: ShutterFrame
    let resumePressed: Bool
    let reduceMotion: Bool

    init(active: Bool) {
        self.frame = ShutterFrame.resting(isMetering: active, isFrozen: false)
        self.resumePressed = false
        self.reduceMotion = false
    }

    init(frame: ShutterFrame, resumePressed: Bool = false, reduceMotion: Bool = false) {
        self.frame = frame
        self.resumePressed = resumePressed
        self.reduceMotion = reduceMotion
    }

    var body: some View {
        let effectiveScale = resumePressed ? 0.94 : frame.scale
        let effectiveY = resumePressed ? 1.5 : frame.translateY
        let effectiveRimTop = resumePressed ? 0.12 : frame.rimTopAlpha
        let effectiveShadowY = resumePressed ? 0.7 : frame.shadowY
        let effectiveShadowRadius = resumePressed ? 1.4 : frame.shadowRadius
        let effectiveRecessAlpha = resumePressed ? 0.85 : frame.recessShadowAlpha

        ZStack {
            // Outer machined ring (#393A3D -> #E04624, 1.0 -> 1.5 pt).
            Circle()
                .strokeBorder(
                    ShutterPalette.mixRingColor(vermilionMix: frame.ringVermilionMix),
                    lineWidth: frame.ringWidth
                )

            // Milled housing recess underneath dome (inset 4.5 pt).
            Circle()
                .fill(Color(red: 0.051, green: 0.055, blue: 0.063))
                .overlay {
                    Circle()
                        .strokeBorder(Color.black.opacity(effectiveRecessAlpha), lineWidth: 2)
                        .blur(radius: 1.5)
                        .clipShape(Circle())
                }
                .padding(4.5)

            // 50x50 pt domed metal shutter cap (inset 5 pt).
            Circle()
                .fill(
                    RadialGradient(
                        colors: [
                            Color(red: 0.29, green: 0.29, blue: 0.302),
                            Color(red: 0.169, green: 0.169, blue: 0.180),
                            Color(red: 0.102, green: 0.102, blue: 0.110)
                        ],
                        center: UnitPoint(x: 0.42, y: frame.specularCenterY),
                        startRadius: 1,
                        endRadius: 30
                    )
                )
                .overlay {
                    Circle()
                        .strokeBorder(
                            LinearGradient(
                                colors: [.white.opacity(effectiveRimTop), .black.opacity(0.55)],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 1
                        )
                }
                .overlay {
                    Image(systemName: "play.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(MeterStyle.paperWhite)
                        .offset(x: 1)
                        .opacity(frame.showPlayIcon ? 1 : 0)
                        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: frame.showPlayIcon)
                        .allowsHitTesting(false)
                }
                .shadow(color: .black.opacity(0.58), radius: effectiveShadowRadius, y: effectiveShadowY)
                .padding(5)
                .scaleEffect(effectiveScale)
                .offset(y: effectiveY)
        }
    }
}

extension View {
    func meterForm() -> some View {
        scrollContentBackground(.hidden)
            .background(MeterStyle.body)
            .tint(MeterStyle.amber)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(MeterStyle.body, for: .navigationBar)
            .preferredColorScheme(.dark)
    }

    func meterSection() -> some View {
        listRowBackground(MeterStyle.line.opacity(0.35))
            .listRowSeparatorTint(MeterStyle.line)
    }
}
