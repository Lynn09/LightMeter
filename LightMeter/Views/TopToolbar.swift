import SwiftUI

struct TopToolbar: View {
    let currentFilm: FilmPreset
    let calibration: FilmCalibration
    let effectiveISO: Int
    let currentEV: Double?
    let lockedDistance: Double?
    let isExpanded: Bool
    let onFilmButtonTap: () -> Void

    var body: some View {
        HStack {
            Button(action: onFilmButtonTap) {
                HStack(spacing: MeterStyle.gap) {
                    FilmMarkView(film: currentFilm).frame(width: 31, height: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(currentFilm.name).font(.headline.weight(.medium)).lineLimit(1).minimumScaleFactor(0.7)
                        HStack(spacing: 6) {
                            Text(calibration.displayRange(for: currentFilm))
                            if let lockedDistance {
                                Label(DistanceDisplay().string(lockedDistance), systemImage: "lock.fill")
                                    .foregroundStyle(MeterStyle.paperWhite)
                                    .accessibilityLabel(String(localized: "距离已锁定 \(DistanceDisplay().string(lockedDistance))"))
                            }
                        }
                        .font(MeterStyle.label).foregroundStyle(MeterStyle.secondary).lineLimit(1).minimumScaleFactor(0.75)
                    }
                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down").font(.caption)
                }
            }
            .buttonStyle(.plain)
            .accessibilityHint("展开或收起胶片选择")
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(effectiveISO == currentFilm.iso ? "ISO \(currentFilm.iso)" : "EI \(effectiveISO)").font(MeterStyle.label).foregroundStyle(MeterStyle.secondary).lineLimit(1).minimumScaleFactor(0.75)
                Text("EV100  \(currentEV.flatMap { $0.isFinite ? String(format: "%.1f", locale: .current, $0) : nil } ?? "—")")
                    .font(.headline.weight(.medium)).monospacedDigit()
            }
        }
        .foregroundStyle(MeterStyle.paper)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .padding(.horizontal, MeterStyle.inset)
        .padding(.vertical, MeterStyle.gap)
    }
}
