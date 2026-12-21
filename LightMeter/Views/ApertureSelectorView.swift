import SwiftUI

struct ExposureDial: View {
    let values: [Double]
    let selection: Double?
    let format: (Double) -> String
    var allowsAutomatic = true
    let onSelect: (Double?) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @GestureState private var translation: CGFloat = 0
    @ScaledMetric(relativeTo: .subheadline) private var scaledStep: CGFloat = 74
    private var step: CGFloat { min(102, scaledStep) }

    private var stops: [Double?] { (allowsAutomatic ? [nil] : []) + values }
    private var selectedIndex: Int { stops.firstIndex(of: selection) ?? 0 }

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let position = indexPosition(for: translation)
            ZStack {
                Capsule().fill(MeterStyle.vermilion)
                    .frame(width: 14, height: 2)
                    .offset(y: 21)
                    .accessibilityHidden(true)

                HStack(spacing: 0) {
                    ForEach(stops.indices, id: \.self) { index in
                        let centered = index == Int(position.rounded())
                        Button {
                            select(index)
                        } label: {
                            Text(stops[index].map(format) ?? String(localized: "自动"))
                                .font(.subheadline.weight(.medium).monospacedDigit())
                                .lineLimit(1).minimumScaleFactor(0.65)
                                .scaleEffect(centered ? 1.12 : 0.95)
                                .foregroundStyle(centered ? MeterStyle.paperWhite : MeterStyle.paper.opacity(0.72))
                                .frame(width: step, height: 48)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(index == selectedIndex ? .isSelected : [])
                        .accessibilityHidden(CGFloat(abs(index - selectedIndex)) * step > width / 2)
                    }
                }
                .fixedSize()
                .offset(x: (width - step) / 2 - position * step)
                .frame(width: width, alignment: .leading)
                .clipped()
                .mask {
                    LinearGradient(stops: [
                        .init(color: .clear, location: 0),
                        .init(color: .white, location: 0.30),
                        .init(color: .white, location: 0.70),
                        .init(color: .clear, location: 1)
                    ], startPoint: .leading, endPoint: .trailing)
                }
            }
            .contentShape(Rectangle())
            .highPriorityGesture(
                DragGesture(minimumDistance: 8, coordinateSpace: .global)
                    .updating($translation) { value, state, _ in state = value.translation.width }
                    .onEnded { value in
                        let momentum = value.predictedEndTranslation.width - value.translation.width
                        let travel = value.translation.width + min(step * 3, max(-step * 3, momentum))
                        select(Int(indexPosition(for: travel).rounded()))
                    }
            )
        }
        .frame(height: 48)
        .padding(.horizontal, 16)
    }

    private func indexPosition(for translation: CGFloat) -> CGFloat {
        min(CGFloat(stops.count - 1), max(0, CGFloat(selectedIndex) - translation / step))
    }

    private func select(_ index: Int) {
        withAnimation(reduceMotion ? nil : MeterStyle.settle) {
            onSelect(stops[index])
        }
    }
}
