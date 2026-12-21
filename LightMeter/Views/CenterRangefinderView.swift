import SwiftUI

struct CenterRangefinderView: View {
    let isLocked: Bool

    var body: some View {
        ZStack {
            Rectangle().frame(width: 28, height: 2)
            Rectangle().frame(width: 2, height: 28)
        }
        .foregroundStyle(isLocked ? MeterStyle.vermilion : MeterStyle.paper)
        .shadow(color: .black.opacity(0.8), radius: 2, y: 1)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct DistanceControls: View {
    let reading: RangefinderReading
    let status: String
    let isSupported: Bool
    let onToggleLock: () -> Void

    private var tint: Color { reading.isLocked ? MeterStyle.paperWhite : MeterStyle.paper }
    private var distanceText: String {
        DistanceDisplay().string(reading.meters)
    }

    var body: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                Text(distanceText)
                    .font(.system(size: 22, weight: .medium, design: .default))
                    .monospacedDigit()
                Text(reading.isLocked ? String(localized: "距离已锁定") : (reading.meters == nil ? status : String(localized: "实时测距")))
                    .font(.system(size: 11))
                    .minimumScaleFactor(0.85)
                    .foregroundStyle(tint.opacity(0.75))
            }
            .accessibilityElement(children: .combine)

            Spacer(minLength: 8)

            Button(action: onToggleLock) {
                Label(reading.isLocked ? String(localized: "解锁") : String(localized: "锁定"),
                      systemImage: reading.isLocked ? "lock.fill" : "lock.open")
                    .font(.system(size: 13, weight: .medium))
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 44)
                    .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                    .overlay {
                        if reading.isLocked { RoundedRectangle(cornerRadius: 8).strokeBorder(MeterStyle.vermilion, lineWidth: 1.5) }
                    }
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!isSupported || (reading.meters == nil && !reading.isLocked))
            .accessibilityLabel(reading.isLocked ? String(localized: "解锁测距") : String(localized: "锁定测距"))
            .accessibilityHint("锁定当前距离，再次点击恢复实时测距")
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(MeterStyle.line.opacity(0.42), in: RoundedRectangle(cornerRadius: 10))
        .overlay {
            RoundedRectangle(cornerRadius: 10)
                .stroke(tint.opacity(0.2), lineWidth: 0.5)
                .allowsHitTesting(false)
        }
        .padding(.horizontal, 16)
    }
}
