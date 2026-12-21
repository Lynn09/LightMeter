import SwiftUI
import Combine

struct LongExposureView: View {
    let film: FilmPreset
    let aperture: Double
    let base: Double
    let onRecord: (LongExposure) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @State private var ndStops = 0
    @State private var correction = 0.0
    @State private var deadline: ContinuousClock.Instant?
    @State private var remaining = 0.0
    @State private var finished = false
    @State private var previousIdleSetting = false
    private let tick = Timer.publish(every: 0.1, on: .main, in: .common).autoconnect()
    private let corrections: [Double] = [0, 1.0/3, 0.5, 2.0/3, 1, 1.33, 1.5, 1.67, 2, 2.5, 3, 3.5, 4, 4.5, 5, 5.5, 6]

    var body: some View {
        NavigationStack {
            if let exposure = LongExposure(base: base, ndStops: ndStops, extraStops: correction) {
                Form {
                    Section {
                        VStack(spacing: 8) {
                            Text(deadline != nil ? String(localized: "剩余时间") : finished ? String(localized: "计时结束 · 请关闭快门") : String(localized: "建议曝光时间"))
                                .font(.subheadline)
                            Text(durationText(deadline != nil ? remaining : exposure.seconds))
                                .font(.system(size: 45, weight: .medium, design: .rounded))
                                .foregroundStyle(.yellow).monospacedDigit().minimumScaleFactor(0.5).lineLimit(1)
                            Text("\(film.name) · \(ExposureCalculator.formatAperture(aperture))")
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 8)
                    }
                    Section {
                        LabeledContent("基础快门", value: ExposureCalculator.formatShutterSpeed(base))
                        Picker("ND 减光", selection: $ndStops) {
                            ForEach(0...20, id: \.self) { index in
                                Text(index == 1 ? String(localized: "1 档") : String(localized: "\(index) 档")).tag(index)
                            }
                        }
                        LabeledContent("减光后", value: durationText(exposure.filtered))
                        Picker("倒易律补偿", selection: $correction) {
                            ForEach(corrections, id: \.self) { stop in
                                Text(stop == 0 ? String(localized: "不补偿") : String(format: "+%.2f EV", locale: .current, stop)).tag(stop)
                            }
                        }
                    } footer: {
                        Text(reference)
                    }
                    .disabled(deadline != nil)
                    Section {
                        if deadline != nil {
                            Button("停止计时", role: .destructive) { stop() }
                        } else {
                            Button(finished ? String(localized: "再次计时") : String(localized: "开始 B 门计时")) {
                                finished = false
                                remaining = exposure.seconds
                                deadline = ContinuousClock.now.advanced(by: .seconds(exposure.seconds))
                                previousIdleSetting = UIApplication.shared.isIdleTimerDisabled
                                UIApplication.shared.isIdleTimerDisabled = true
                            }
                            .disabled(!(1...86400).contains(exposure.seconds))
                            Button("记录这张并返回") { onRecord(exposure) }
                        }
                    } footer: {
                        Text("支持 1 秒至 24 小时。请手动开关相机快门，保持本页在前台以接收结束震动。")
                    }
                }
                .navigationTitle("ND 与长曝光")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("返回") { dismiss() }.disabled(deadline != nil) }
                .interactiveDismissDisabled(deadline != nil)
                .onChange(of: ndStops) { _ in finished = false }
                .onChange(of: correction) { _ in finished = false }
                .onReceive(tick) { _ in updateTimer() }
                .onChange(of: phase) { if $0 == .active { updateTimer() } }
                .onDisappear { stop() }
            } else {
                Text("请返回取景页重新测光")
            }
        }
    }

    private func durationText(_ seconds: Double) -> String {
        if seconds < 1 && deadline == nil { return String(format: "1/%.3g s", locale: .current, 1 / seconds) }
        if seconds < 60 { return String(format: "%.2f s", locale: .current, seconds) }
        guard seconds <= 86400 else { return String(format: NSLocalizedString("%.2f 小时", comment: ""), locale: .current, seconds / 3600) }
        let total = Int(seconds.rounded(.up))
        return String(format: "%02d:%02d:%02d", locale: .current, total / 3600, total / 60 % 60, total % 60)
    }

    private var reference: String {
        // Fujifilm RVP50 and RDP III data sheets include the indicated CC filters.
        if film == .velvia50 {
            return String(localized: "富士参考（含校色滤镜）：4 秒 5M +⅓ 档，8 秒 7.5M +½ 档，16 秒 10M +⅔ 档，32 秒 12.5M +1 档。请手动选择补偿。")
        }
        if film == .provia100F {
            return String(localized: "富士参考：1/4000 至 128 秒无需补偿。4 分钟配 2.5G 滤镜增加 ⅓ 档。请手动选择补偿。")
        }
        return String(localized: "按胶片资料或试拍结果手动选择补偿。此处将补偿档数折算为延长曝光时间。")
    }

    private func updateTimer() {
        guard let deadline else { return }
        let interval = ContinuousClock.now.duration(to: deadline).components
        remaining = Double(interval.seconds) + Double(interval.attoseconds) / 1e18
        if remaining <= 0 {
            stop()
            finished = true
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        }
    }

    private func stop() {
        guard deadline != nil else { return }
        deadline = nil
        UIApplication.shared.isIdleTimerDisabled = previousIdleSetting
    }
}
