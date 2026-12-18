import SwiftUI

/// Row-major EV offsets relative to the recommended exposure, including user compensation.
struct ZoneMeteringOverlay: View {
    @ObservedObject var viewModel: MeteringViewModel
    let reading: ZoneMeteringReading?

    var body: some View {
        let locked = !viewModel.meteringPoints.isEmpty
        let offsets = locked
            ? viewModel.meteringPoints.map { ($0.zonePosition ?? 5) - 5 }
            : reading.map(viewModel.liveZoneOffsets) ?? []
        let clipped = locked ? viewModel.meteringPoints.map(\.isClipped) : reading?.cells.map(\.isClipped) ?? []
        GeometryReader { geometry in
            let width = geometry.size.width / 3
            let height = geometry.size.height / 3
            Path { path in
                for step in [CGFloat(1), 2] {
                    path.move(to: CGPoint(x: width * step, y: 0))
                    path.addLine(to: CGPoint(x: width * step, y: height * 3))
                    path.move(to: CGPoint(x: 0, y: height * step))
                    path.addLine(to: CGPoint(x: width * 3, y: height * step))
                }
            }
            .stroke(.white.opacity(0.45), lineWidth: 0.7)
            .shadow(radius: 1)
            if offsets.count == 9 && clipped.count == 9 {
                ForEach(0..<9, id: \.self) { index in
                    let row = CGFloat(index / 3)
                    let column = CGFloat(index % 3)
                    badge(offsets[index], clipped: clipped[index], locked: locked)
                        .position(x: (column + 0.5) * width, y: (row + 0.5) * height + (1 - row) * min(16, height / 5))
                        .accessibilityLabel("第\(index + 1)区")
                }
            }
        }
    }

    private func badge(_ value: Double, clipped: Bool, locked: Bool) -> some View {
        let risk = viewModel.filmCalibration.risk(relativeEV: value)
        return HStack(spacing: 3) {
            if risk != .safe {
                Image(systemName: risk == .highlight ? "arrow.up" : "arrow.down")
                    .foregroundStyle(risk == .highlight ? Color.orange : .cyan)
            }
            Text(String(format: "%+.1f", abs(value) < 0.05 ? 0 : value))
            if clipped { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
        }
        .font(.caption.monospacedDigit().weight(.semibold))
        .foregroundStyle(locked ? Color.yellow : .white)
        .padding(.horizontal, 7)
        .padding(.vertical, 4)
        .background(.black.opacity(0.68), in: Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityValue(String(format: "%+.1f EV", value) + (clipped ? "，预览截断" : ""))
    }
}
