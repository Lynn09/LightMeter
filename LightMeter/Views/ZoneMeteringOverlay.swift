import SwiftUI

extension ZoneMap {
    func tint(_ cell: Cell) -> Color {
        if cell.id == low { return MeterStyle.shadow }
        if cell.id == high { return MeterStyle.amber }
        return MeterStyle.paper
    }

    func scaleTitle(_ cell: Cell) -> String {
        if cell.id == low { return String(localized: "暗部 \(title(cell))") }
        if cell.id == high { return String(localized: "高光 \(title(cell))") }
        return String(localized: "选区 \(title(cell))")
    }

    func title(_ cell: Cell) -> String {
        if cell.id == low { return "↓ " + cell.coordinate }
        if cell.id == high { return "↑ " + cell.coordinate }
        return cell.coordinate
    }
}

struct ZoneMeteringOverlay: View {
    let divisions: Int
    let map: ZoneMap
    let calibration: FilmCalibration
    let select: (Int) -> Void

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width / CGFloat(divisions)
            let height = geometry.size.height / CGFloat(divisions)
            Path { path in
                for line in 1..<divisions {
                    let step = CGFloat(line)
                    path.move(to: CGPoint(x: width * step, y: 0))
                    path.addLine(to: CGPoint(x: width * step, y: geometry.size.height))
                    path.move(to: CGPoint(x: 0, y: height * step))
                    path.addLine(to: CGPoint(x: geometry.size.width, y: height * step))
                }
            }
            .stroke(MeterStyle.paper.opacity(0.38), lineWidth: 0.7)
            .allowsHitTesting(false)
            ForEach(map.cells) { cell in
                let row = cell.id / divisions
                let column = cell.id % divisions
                let focused = map.selected == cell.id
                Button { select(cell.id) } label: {
                    badge(cell)
                        .offset(y: row == 0 ? max(0, min(height - 17, 63 - height / 2)) : row == divisions - 1 ? -max(0, min(height - 17, 74 - height / 2)) : 0)
                        .frame(width: width, height: height)
                        .contentShape(Rectangle())
                        .overlay {
                            if focused { Rectangle().strokeBorder(map.tint(cell), lineWidth: 2) }
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(cell.id == map.low ? String(localized: "\(cell.coordinate) 最暗区")
                    : cell.id == map.high ? String(localized: "\(cell.coordinate) 最亮区")
                    : String(localized: "\(cell.coordinate) 区"))
                .accessibilityValue(String(format: "%+.1f EV", locale: .current, cell.offset) + (cell.clipped ? String(localized: "，预览截断") : ""))
                .accessibilityHint("在分区尺上定位，再点一次恢复明暗标记")
                .accessibilityAddTraits(focused ? .isSelected : [])
                .position(x: (CGFloat(column) + 0.5) * width, y: (CGFloat(row) + 0.5) * height)
            }
        }
    }

    private func badge(_ cell: ZoneMap.Cell) -> some View {
        let risk = calibration.risk(relativeEV: cell.offset)
        let marked = map.selected == cell.id || cell.id == map.low || cell.id == map.high
        return VStack(spacing: 0) {
            HStack(spacing: 2) {
                Text(map.title(cell))
                if cell.clipped { Image(systemName: "exclamationmark.triangle.fill") }
            }
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(marked ? map.tint(cell) : MeterStyle.paper.opacity(0.8))
            Text(String(format: "%+.1f", locale: .current, abs(cell.offset) < 0.05 ? 0 : cell.offset))
                .font(.system(size: 13, weight: .medium).monospacedDigit())
                .foregroundStyle(risk == .shadow ? MeterStyle.shadow : MeterStyle.paper)
        }
        .lineLimit(1)
        .padding(.horizontal, 5)
        .padding(.vertical, 3)
        .background {
            if risk == .highlight {
                Canvas { context, size in
                    var stripes = Path()
                    for x in stride(from: -size.height, through: size.width, by: 8) {
                        stripes.move(to: CGPoint(x: x, y: size.height))
                        stripes.addLine(to: CGPoint(x: x + size.height, y: 0))
                    }
                    context.stroke(stripes, with: .color(MeterStyle.amber.opacity(0.4)), lineWidth: 3)
                }.background(.black)
            } else {
                Color.black.opacity(marked ? 0.84 : 0.54)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: MeterStyle.corner))
        .overlay {
            if marked {
                RoundedRectangle(cornerRadius: MeterStyle.corner).strokeBorder(map.tint(cell), lineWidth: 1)
            }
        }
    }
}
