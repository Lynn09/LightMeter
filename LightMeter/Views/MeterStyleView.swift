import SwiftUI

enum MeterStyle {
    private static func color(_ token: SRGBColor) -> Color {
        Color(red: token.r, green: token.g, blue: token.b)
    }

    /// Deep Graphite #1B1C1E
    static let body = color(MeterTokens.body)
    /// Warm Ivory #EFECE2 — primary text and marks.
    static let paper = color(MeterTokens.paper)
    /// Warm Paper #F3EFE6 — emphasised readouts and selected labels.
    static let paperWhite = color(MeterTokens.paperWhite)
    /// Dial Vermilion #E04624 — only for fine selection marks and pointers, never body text.
    static let vermilion = color(MeterTokens.vermilion)
    /// Highlight semantic (zebra, brightest zone, warnings). Kept distinct from the accent.
    static let amber = color(MeterTokens.amber)
    /// Muted Stone #8A8984 — secondary text, ≥4.5:1 on Deep Graphite.
    static let secondary = color(MeterTokens.secondary)
    static let line = color(MeterTokens.line)
    /// Shadow semantic (darkest zone).
    static let shadow = color(MeterTokens.shadow)
    static let glass = Color.black.opacity(0.58)
    static let inset: CGFloat = MeterTokens.inset
    static let gap: CGFloat = MeterTokens.gap
    static let target: CGFloat = MeterTokens.target
    static let corner: CGFloat = MeterTokens.corner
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
