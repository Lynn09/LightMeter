import SwiftUI

// MARK: - Zone Scale View

/// 向右拖动增加曝光，双击复位。
/// 宽容度框宽度固定，仅作为参考显示
struct ZoneScaleView: View {

    // MARK: - Properties

    /// 宽容度最小 Zone（仅用于显示高亮框位置）
    let minZone: Double

    /// 宽容度最大 Zone（仅用于显示高亮框位置）
    let maxZone: Double

    /// 测光点数组
    let meteringPoints: [MeteringPoint]

    /// 快门偏移变化回调（拖动中）
    var onShutterOffsetChange: ((Double) -> Void)?

    /// 快门偏移结束回调（拖动结束）
    var onShutterOffsetEnd: ((Double) -> Void)?

    /// 渐变条高度
    var onReset: (() -> Void)?
    var gradientHeight: CGFloat = 32

    /// Zone 标签
    private let zoneLabels = ["0", "I", "II", "III", "IV", "V", "VI", "VII", "VIII", "IX", "X"]

    /// 11个 Zone 的颜色（从黑到白）
    private let zoneColors: [Color] = [
        Color(hex: "#000000")!, // Zone 0: 纯黑
        Color(hex: "#1A1A1A")!, // Zone I
        Color(hex: "#333333")!, // Zone II
        Color(hex: "#4D4D4D")!, // Zone III
        Color(hex: "#666666")!, // Zone IV
        Color(hex: "#808080")!, // Zone V: 中灰
        Color(hex: "#999999")!, // Zone VI
        Color(hex: "#B3B3B3")!, // Zone VII
        Color(hex: "#CCCCCC")!, // Zone VIII
        Color(hex: "#E6E6E6")!, // Zone IX
        Color(hex: "#FFFFFF")!  // Zone X: 纯白
    ]

    // MARK: - State

    /// 是否正在拖动
    @State private var isDragging: Bool = false

    // MARK: - Body

    var body: some View {
        VStack(spacing: 8) {
            // Zone 标签行
            zoneLabelsRow

            // 渐变条容器（包含宽容度框和测光点）
            gradientBarContainer
        }
        .padding(.vertical, 12)
        .background(Color.black)
    }

    // MARK: - Subviews

    /// Zone 标签行
    private var zoneLabelsRow: some View {
        GeometryReader { geometry in
            let zoneWidth = geometry.size.width / 11

            HStack(spacing: 0) {
                ForEach(0..<11, id: \.self) { index in
                    Text(zoneLabels[index])
                        .font(.system(size: 10, weight: index == 5 ? .semibold : .regular))
                        .foregroundColor(index == 5 ? .white : Color(hex: "#8E8E93"))
                        .frame(width: zoneWidth)
                }
            }
        }
        .frame(height: 16)
    }

    /// 渐变条容器
    private var gradientBarContainer: some View {
        GeometryReader { geometry in
            let totalWidth = geometry.size.width
            let zoneWidth = totalWidth / 11

            ZStack {
                // 渐变背景
                gradientBackground

                // 宽容度标记（固定位置，仅作为参考）
                dynamicRangeMarker(zoneWidth: zoneWidth)

                // 测光点标记（随快门偏移移动）
                meteringPointMarkers(zoneWidth: zoneWidth)

            }
            .contentShape(Rectangle())
            .gesture(DragGesture().onChanged { value in
                isDragging = true
                onShutterOffsetChange?(-value.translation.width / zoneWidth)
            }.onEnded { value in
                isDragging = false
                onShutterOffsetEnd?(-value.translation.width / zoneWidth)
            })
            .onTapGesture(count: 2) { onReset?() }
        }
        .frame(height: gradientHeight)
    }

    /// 渐变背景
    private var gradientBackground: some View {
        LinearGradient(
            gradient: Gradient(colors: zoneColors),
            startPoint: .leading,
            endPoint: .trailing
        )
        .cornerRadius(4)
    }

    /// 宽容度标记（固定位置，仅作为参考）
    private func dynamicRangeMarker(zoneWidth: CGFloat) -> some View {
        let rangeWidth = CGFloat(maxZone - minZone + 1) * zoneWidth
        let baseXOffset = CGFloat(minZone) * zoneWidth

        return Rectangle()
            .fill(Color(hex: "#007AFF")!.opacity(0.15))
            .overlay(
                Rectangle()
                    .stroke(Color(hex: "#007AFF")!, lineWidth: isDragging ? 2 : 1)
            )
            .frame(width: rangeWidth, height: gradientHeight - 4)
            .position(x: baseXOffset + rangeWidth / 2, y: gradientHeight / 2)
            .cornerRadius(4)

    }

    /// 测光点标记（随快门偏移移动）
    private func meteringPointMarkers(zoneWidth: CGFloat) -> some View {
        // The view model already includes exposure compensation and shutter offset.
        // Keep fractional Zone positions; clamp only their on-screen placement.
        ForEach(Array(meteringPoints.enumerated()), id: \.element.id) { index, point in
            let zone = min(10, max(0, point.zonePosition ?? Double(point.zone)))
            meteringPointCircle(point: point, index: index, count: meteringPoints.count)
                .position(x: CGFloat(zone) * zoneWidth + zoneWidth / 2, y: gradientHeight / 2)
        }
    }

    /// 测光点圆圈
    private func meteringPointCircle(point: MeteringPoint, index: Int, count: Int) -> some View {
        Circle()
            .fill(Color(hex: point.color) ?? .blue)
            .frame(width: 16, height: 16)
            .overlay(
                Circle()
                    .stroke(Color.black, lineWidth: 1)
            )
            .opacity(isDragging ? 0.8 : 1.0)
            .scaleEffect(isDragging ? 1.1 : 1.0)
            .animation(.easeInOut(duration: 0.1), value: isDragging)
            .zIndex(Double(count - index))
    }
}
