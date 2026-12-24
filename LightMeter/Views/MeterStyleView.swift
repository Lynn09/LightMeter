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

/// Matte dark, slightly domed metal shutter hub with a fine outer ring.
/// `active` turns the fine ring vermilion (metering in progress / frame held).
struct ShutterKnob: View {
    var active: Bool

    var body: some View {
        ZStack {
            Circle()
                .strokeBorder(active ? MeterStyle.vermilion : MeterStyle.paper.opacity(0.5),
                              lineWidth: active ? 1.5 : 1)
            Circle()
                .fill(RadialGradient(colors: [Color(red: 0.29, green: 0.29, blue: 0.30),
                                              Color(red: 0.17, green: 0.17, blue: 0.18),
                                              Color(red: 0.10, green: 0.10, blue: 0.11)],
                                     center: UnitPoint(x: 0.42, y: 0.36),
                                     startRadius: 1, endRadius: 30))
                .overlay {
                    Circle().strokeBorder(LinearGradient(colors: [.white.opacity(0.20), .black.opacity(0.55)],
                                                         startPoint: .top, endPoint: .bottom),
                                          lineWidth: 1)
                }
                .shadow(color: .black.opacity(0.55), radius: 2.5, y: 1.5)
                .padding(5)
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
