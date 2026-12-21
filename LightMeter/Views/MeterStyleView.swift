import SwiftUI

enum MeterStyle {
    static let body = Color(red: 0.098, green: 0.11, blue: 0.106)
    static let paper = Color(red: 0.937, green: 0.925, blue: 0.886)
    static let amber = Color(red: 0.871, green: 0.71, blue: 0.478)
    static let secondary = Color(red: 0.667, green: 0.686, blue: 0.655)
    static let line = Color(red: 0.225, green: 0.24, blue: 0.225)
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
