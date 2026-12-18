import SwiftUI

/// Row-major EV offsets relative to the recommended exposure, including user compensation.
struct ZoneMeteringOverlay: View {
    @ObservedObject var viewModel: MeteringViewModel
    let reading: ZoneMeteringReading?

    var body: some View {
        let n = viewModel.zoneDivisions
        let locked = !viewModel.meteringPoints.isEmpty
        let offsets = locked
            ? viewModel.meteringPoints.map { ($0.zonePosition ?? 5) - 5 }
            : reading.map(viewModel.liveZoneOffsets) ?? []
        let clipped = locked ? viewModel.meteringPoints.map(\.isClipped) : reading?.cells.map(\.isClipped) ?? []
        GeometryReader { geometry in
            let width = geometry.size.width / CGFloat(n)
            let height = geometry.size.height / CGFloat(n)
            Path { path in
                for line in 1..<n {
                    let step = CGFloat(line)
                    path.move(to: CGPoint(x: width * step, y: 0))
                    path.addLine(to: CGPoint(x: width * step, y: geometry.size.height))
                    path.move(to: CGPoint(x: 0, y: height * step))
                    path.addLine(to: CGPoint(x: geometry.size.width, y: height * step))
                }
            }
            .stroke(.white.opacity(0.45), lineWidth: 0.7)
            .shadow(radius: 1)
            if offsets.count == n * n && clipped.count == n * n {
                ForEach(0..<(n * n), id: \.self) { index in
                    let row = CGFloat(index / n)
                    let column = CGFloat(index % n)
                    badge(offsets[index], clipped: clipped[index], locked: locked)
                        .frame(width: width - 3)
                        .position(x: (column + 0.5) * width,
                                  y: min(geometry.size.height - 72, max(58, (row + 0.5) * height)))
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
        .lineLimit(1)
        .minimumScaleFactor(0.65)
        .padding(.horizontal, 5)
        .padding(.vertical, 4)
        .background {
            if risk == .highlight {
                Canvas { context, size in
                    var stripes = Path()
                    for x in stride(from: -size.height, through: size.width, by: 8) {
                        stripes.move(to: CGPoint(x: x, y: size.height))
                        stripes.addLine(to: CGPoint(x: x + size.height, y: 0))
                    }
                    context.stroke(stripes, with: .color(.orange.opacity(0.5)), lineWidth: 3)
                }
                .background(.black)
                .clipShape(Capsule())
            } else {
                Capsule().fill(.black.opacity(0.68))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityValue(String(format: "%+.1f EV", value) + (clipped ? "，预览截断" : ""))
    }
}
