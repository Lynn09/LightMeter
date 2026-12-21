import SwiftUI

struct FilmSelectorView: View {
    let selectedFilm: FilmPreset
    let onFilmSelected: (FilmPreset) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .caption) private var preferredWidth: CGFloat = 196
    @ScaledMetric(relativeTo: .subheadline) private var preferredHeight: CGFloat = 60

    var body: some View {
        let height = min(96, max(58, preferredHeight))
        GeometryReader { area in
            let width = min(max(0, area.size.width - 16), max(184, preferredWidth))
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: MeterStyle.gap) {
                        ForEach(FilmPreset.allPresets) { film in
                            option(film, width: width, height: height)
                                .id(film.id)
                        }
                    }
                    // Both end stocks can reach the same center position as the middle ones.
                    .padding(.horizontal, (area.size.width - width) / 2)
                }
                .onAppear { proxy.scrollTo(selectedFilm.id, anchor: .center) }
                .onChange(of: area.size) { _ in
                    proxy.scrollTo(selectedFilm.id, anchor: .center)
                }
                .onChange(of: selectedFilm.id) { id in
                    withAnimation(reduceMotion ? nil : MeterStyle.settle) {
                        proxy.scrollTo(id, anchor: .center)
                    }
                }
            }
        }
        .frame(height: height)
        .padding(.bottom, MeterStyle.gap)
    }

    private func option(_ film: FilmPreset, width: CGFloat, height: CGFloat) -> some View {
        let active = film == selectedFilm
        let latitude = FilmCalibration.load(for: film).displayRange(for: film)
        let border = RoundedRectangle(cornerRadius: MeterStyle.corner, style: .continuous)
        return Button { onFilmSelected(film) } label: {
            HStack(spacing: MeterStyle.gap) {
                FilmMarkView(film: film).frame(width: 34, height: 42)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 4) {
                        Text(film.name).font(.subheadline.weight(.semibold))
                        if active {
                            Image(systemName: "checkmark").font(.caption2.bold())
                                .foregroundStyle(MeterStyle.vermilion)
                        }
                    }
                    .foregroundStyle(active ? MeterStyle.paperWhite : MeterStyle.paper)
                    Text("ISO \(film.iso) · \(latitude)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(active ? MeterStyle.paper : MeterStyle.secondary)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.65)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, MeterStyle.gap)
            .frame(width: width, height: height)
            .background(active ? MeterStyle.paper.opacity(0.07) : MeterStyle.line.opacity(0.30), in: border)
            .overlay { border.strokeBorder(active ? MeterStyle.vermilion : MeterStyle.line, lineWidth: active ? 1.5 : 1) }
            .contentShape(border)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(film.name)
        .accessibilityValue("ISO \(film.iso)，宽容度 \(latitude)，\(film.localizedDescription)")
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}
