import SwiftUI

/// The horizontal scale represents stops relative to middle gray (V).
struct ZoneScaleView: View {
    let minZone: Double
    let maxZone: Double
    let meteringPoints: [MeteringPoint]
    let map: ZoneMap?
    let compensation: Double
    let step: Double
    var pointerKick: CGFloat = 0
    var onShutterOffsetChange: (Double) -> Void
    var onShutterOffsetEnd: (Double) -> Void
    var onReset: () -> Void

    private let labels = ["0", "I", "II", "III", "IV", "V", "VI", "VII", "VIII", "IX", "X"]

    private var markerDescription: String {
        guard let map else { return "" }
        return map.markers.map { " · " + map.scaleTitle($0) + String(format: " %+.1f EV", locale: .current, $0.offset) }.joined()
    }

    var body: some View {
        GeometryReader { proxy in
            let unit = proxy.size.width / 11
            let top: CGFloat = map == nil ? 0 : 20
            ZStack(alignment: .topLeading) {
                Canvas { context, size in
                    let pitch = size.width / 11
                    func x(_ zone: Double) -> CGFloat { (CGFloat(zone) + 0.5) * pitch }
                    // A fine bracket marks the stock's usable range, including third stops.
                    var bracket = Path()
                    bracket.move(to: CGPoint(x: x(minZone), y: 7))
                    bracket.addLine(to: CGPoint(x: x(minZone), y: 4))
                    bracket.addLine(to: CGPoint(x: x(maxZone), y: 4))
                    bracket.addLine(to: CGPoint(x: x(maxZone), y: 7))
                    context.stroke(bracket, with: .color(MeterStyle.paper.opacity(0.5)), lineWidth: 1)
                    for i in 0...30 {
                        let major = i.isMultiple(of: 3)
                        let middle = i == 15
                        let height: CGFloat = middle ? 16 : major ? 13 : 6
                        let mark = CGRect(x: x(Double(i) / 3) - 0.5, y: 29 - height, width: 1, height: height)
                        let tone = middle ? MeterStyle.paperWhite : major ? MeterStyle.paper.opacity(0.85) : MeterStyle.secondary.opacity(0.7)
                        context.fill(Path(mark), with: .color(tone))
                    }
                    if let map {
                        for cell in map.cells {
                            let dot = CGRect(x: x(cell.position) - 2, y: 9, width: 4, height: 4)
                            context.fill(Path(ellipseIn: dot), with: .color(MeterStyle.paper.opacity(0.45)))
                        }
                        for cell in map.markers {
                            let pin = CGRect(x: x(cell.position) - 1.5, y: 7, width: 3, height: 23)
                            context.fill(Path(pin), with: .color(map.tint(cell)))
                        }
                        return
                    }
                    let pointerX = x(min(10, max(0, 5 + compensation))) + pointerKick
                    let pointer = CGRect(x: pointerX - 1, y: 9, width: 2, height: 21)
                    context.fill(Path(roundedRect: pointer, cornerRadius: 1), with: .color(MeterStyle.vermilion))
                    for point in meteringPoints {
                        let zone = point.zonePosition ?? Double(point.zone)
                        let rect = CGRect(x: x(min(10, max(0, zone))) - 4, y: 8, width: 8, height: 8)
                        let marker = Path(ellipseIn: rect)
                        let color = meteringPoints.count > 5 ? MeterStyle.paper : point.swiftColor
                        context.fill(marker, with: .color(color))
                        context.stroke(marker, with: .color(MeterStyle.body), lineWidth: 1)
                    }
                }
                .offset(y: top)
                if let map {
                    ForEach(map.markers) { cell in
                        let target = unit * (CGFloat(cell.position) + 0.5)
                        let other = map.markers.last.map { unit * (CGFloat($0.position) + 0.5) } ?? target
                        let left = map.markers.first.map { unit * (CGFloat($0.position) + 0.5) } ?? target
                        let mid = min(proxy.size.width - 74, max(74, (left + other) / 2))
                        let paired = map.markers.count == 2
                        let center = paired && cell.id == map.low ? min(mid - 36, target)
                            : paired ? max(mid + 36, target) : target
                        let labelX = max(36, min(proxy.size.width - 36, center))
                        Path { path in
                            path.move(to: CGPoint(x: labelX, y: 16))
                            path.addLine(to: CGPoint(x: target, y: 27))
                        }.stroke(map.tint(cell), lineWidth: 1)
                        Text(map.scaleTitle(cell))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(map.tint(cell))
                            .lineLimit(1).minimumScaleFactor(0.72).frame(width: 70)
                            .position(x: labelX, y: 8)
                    }
                }
                HStack(spacing: 0) {
                    ForEach(labels.indices, id: \.self) { i in
                        Text(labels[i])
                            .font(.system(size: 11, weight: i == 5 ? .semibold : .regular))
                            .foregroundStyle(i == 5 ? MeterStyle.paperWhite : MeterStyle.secondary)
                            .frame(width: unit)
                    }
                }
                .padding(.top, 35 + top)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 4)
                .onChanged { onShutterOffsetChange(-$0.translation.width / max(unit, 1)) }
                .onEnded { onShutterOffsetEnd(-$0.translation.width / max(unit, 1)) })
            .onTapGesture(count: 2, perform: onReset)
        }
        .frame(height: map == nil ? 54 : 74)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("分区尺，曝光补偿")
        .accessibilityValue(String(format: NSLocalizedString("%+.1f EV，胶片范围 %.1f 到 %.1f 区", comment: ""), locale: .current, compensation, minZone, maxZone) + markerDescription)
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: onShutterOffsetEnd(-step)
            case .decrement: onShutterOffsetEnd(step)
            @unknown default: break
            }
        }
        .accessibilityAction(named: "归零", onReset)
    }
}
