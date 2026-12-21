import SwiftUI

struct FilmCalibrationView: View {
    let film: FilmPreset
    @Binding var calibration: FilmCalibration

    var body: some View {
        Section {
            DisclosureGroup {
                Stepper("暗部下限  \(formatted(calibration.shadowEV))",
                        value: thirds(\.shadowThirds), in: FilmCalibration.shadowRange)
                Stepper("高光上限  \(formatted(calibration.highlightEV))",
                        value: thirds(\.highlightThirds), in: FilmCalibration.highlightRange)
                Text("以中灰为 0 EV，按 1/3 档调整。可用同款胶片包围曝光，冲扫后找出仍能分辨纹理的最暗和最亮两档。预设为估算值。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                if calibration.isCustom {
                    Button("恢复胶片预设") {
                        apply(FilmCalibration.load(for: film, defaults: nil))
                    }
                }
            } label: {
                LabeledContent(calibration.isCustom ? String(localized: "自定宽容度") : String(localized: "预估宽容度"),
                               value: calibration.displayRange(for: film))
            }
            .monospacedDigit()
        } header: {
            Text("胶片标定 · \(film.name)")
        }
    }

    private func formatted(_ value: Double) -> String {
        String(format: "%+.1f EV", locale: .current, value)
    }

    private func thirds(_ key: KeyPath<FilmCalibration, Int>) -> Binding<Int> {
        Binding(get: { calibration[keyPath: key] }, set: { value in
            apply(FilmCalibration(shadowThirds: key == \.shadowThirds ? value : calibration.shadowThirds,
                                  highlightThirds: key == \.highlightThirds ? value : calibration.highlightThirds))
        })
    }

    private func apply(_ value: FilmCalibration) {
        value.save(for: film)
        calibration = value
    }
}
