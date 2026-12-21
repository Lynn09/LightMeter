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
