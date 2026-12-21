import SwiftUI

@MainActor
final class ReadingHistory: ObservableObject {
    let store = ReadingStore()
    @Published private(set) var records: [FrameRecord] = []
    @Published private(set) var saving = false
    @Published var errorMessage: String?
    private var failed: (FrameRecord, PreviewPhoto?)?

    func load() async {
        do { records = try await store.load() }
        catch { errorMessage = String(localized: "无法加载记录。请检查设备存储空间后重试。") }
    }

    typealias HDCapture = Task<(image: CGImage, presentationTime: Double)?, Never>

    func save(_ record: FrameRecord, photo: PreviewPhoto?, hd: HDCapture? = nil) {
        guard !saving else { return }
        saving = true
        Task {
            defer { saving = false }
            do {
                _ = try await store.save(record, photo: photo)
                failed = nil
                // The metering photo is already durable. A failed attachment must never
                // trigger the main record retry path or request another exposure.
                if let hd, let photo, let capture = await hd.value,
                   let larger = photo.highResolutionSource(capture.image) {
                    do {
                        let image = try await Task.detached(priority: .userInitiated) {
                            try larger.render()
                        }.value
                        try await store.attachHD(record.id, image: image, presentationTime: capture.presentationTime)
                    } catch {
                        #if DEBUG
                        print("[LightMeter HD] attachment failed: \(error.localizedDescription)")
                        #endif
                    }
                }
                await load()
            } catch {
                hd?.cancel()
                failed = (record, photo)
                errorMessage = String(localized: "未能保存这次测光。请检查剩余空间后重试。")
            }
        }
    }

    func retry() {
        if let (record, photo) = failed { save(record, photo: photo) }
        else { Task { await load() } }
    }

    func discardFailure() { failed = nil }
}

struct ReadingHistoryView: View {
    @ObservedObject var history: ReadingHistory
    @State private var removing: FrameRecord?
    @State private var deletionFailed = false

    @Environment(\.calendar) private var calendar
    @State private var query = ""

    private struct Day: Identifiable {
        let id: Date
        let shots: [FrameRecord]
    }

    private var days: [Day] {
        let terms = query.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        let matches = history.records.filter { shot in
            guard !terms.isEmpty else { return true }
            let searchable = shot.film + " " + shot.caption
            return terms.allSatisfy { searchable.localizedStandardContains($0) }
        }
        // ReadingStore already orders each day's records newest first, with ties by UUID.
        let groups = Dictionary(grouping: matches) { calendar.startOfDay(for: $0.date) }
        return groups.map { Day(id: $0.key, shots: $0.value) }.sorted { $0.id > $1.id }
    }

    var body: some View {
        let timeline = days
        List {
            ForEach(timeline) { day in
                Section {
                    ForEach(day.shots) { shot in
                        NavigationLink {
                            ReadingDetail(shot: shot, history: history)
                        } label: {
                            timelineRow(shot)
                        }
                        .swipeActions {
                            Button("删除", role: .destructive) { removing = shot }
                        }
                    }
                    .listRowBackground(MeterStyle.line.opacity(0.35))
                    .listRowSeparatorTint(MeterStyle.line)
                } header: {
                    HStack {
                        Text(day.id, format: .dateTime.year().month().day().weekday())
                            .foregroundStyle(MeterStyle.paper)
                        Spacer()
                        Text("\(day.shots.count) 条")
                            .monospacedDigit()
                            .foregroundStyle(MeterStyle.secondary)
                    }
                    .font(MeterStyle.label)
                    .textCase(nil)
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(MeterStyle.body)
        .overlay {
            if timeline.isEmpty {
                VStack(spacing: MeterStyle.gap) {
                    Image(systemName: history.records.isEmpty ? "lightmeter" : "magnifyingglass")
                        .font(.title2)
                        .foregroundStyle(MeterStyle.amber)
                    Text(history.records.isEmpty ? String(localized: "还没有测光记录") : String(localized: "没有匹配的记录"))
                        .font(.headline)
                        .foregroundStyle(MeterStyle.paper)
                    Text(history.records.isEmpty ? String(localized: "开启「测光并拍照」后，照片和参数会保存在这里。") : String(localized: "试试其他卷名、张号或胶片名。"))
                        .font(.subheadline)
                        .foregroundStyle(MeterStyle.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding(MeterStyle.inset)
                .allowsHitTesting(false)
            }
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "卷名、张号或胶片名")
        .navigationTitle("测光记录")
        .navigationBarTitleDisplayMode(.inline)
        .tint(MeterStyle.amber)
        .confirmationDialog("删除这条记录、取景照片及所有冲扫副本？", isPresented: Binding(
            get: { removing != nil }, set: { if !$0 { removing = nil } }),
            titleVisibility: .visible, presenting: removing) { shot in
            Button("删除", role: .destructive) {
                Task {
                    do {
                        try await history.store.delete(shot.id)
                        await history.load()
                    } catch { deletionFailed = true }
                }
            }
        }
        .alert("未能删除记录", isPresented: $deletionFailed) { Button("好") {} }
    }

    private func timelineRow(_ shot: FrameRecord) -> some View {
        HStack(spacing: 12) {
            ReadingImage(store: history.store, shot: shot, thumbnail: true)
                .frame(width: 64, height: 76)
                .background(MeterStyle.body)
                .clipShape(RoundedRectangle(cornerRadius: MeterStyle.corner))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(shot.date, format: .dateTime.hour().minute().second())
                    .font(MeterStyle.label.monospacedDigit())
                    .foregroundStyle(MeterStyle.amber)
                Text(shot.film).font(.headline)
                Text(shot.settings).font(.subheadline.monospacedDigit())
                if !shot.caption.isEmpty {
                    Text(shot.caption)
                        .font(.caption)
                        .foregroundStyle(MeterStyle.secondary)
                        .lineLimit(2)
                }
            }
            .foregroundStyle(MeterStyle.paper)
        }
        .padding(.vertical, 4)
    }
}

extension FrameRecord {
    var settings: String {
        "\(ExposureCalculator.formatAperture(aperture))    \(ExposureCalculator.formatShutterSpeed(shutter))    EI \(ei)"
    }
    var caption: String {
        let title = rollName ?? roll.map { String(localized: "第 \($0) 卷") }
        let frame = frameLabel ?? number.map(String.init)
        return [title, frame.map { $0.hasPrefix("#") ? $0 : "#\($0)" }]
            .compactMap { $0 }.joined(separator: " · ")
    }
}

private struct ReadingImage: View {
    let store: ReadingStore
    let shot: FrameRecord
    let thumbnail: Bool
    var highResolution = false
    @State private var image: CGImage?
    @State private var unavailable = false

    var body: some View {
        Group {
            if let image {
                Image(decorative: image, scale: 1).resizable().aspectRatio(contentMode: thumbnail ? .fill : .fit)
            } else if shot.hasPhoto != true || unavailable {
                if thumbnail { Image(systemName: "lightmeter").foregroundStyle(MeterStyle.secondary) }
                else { Text(unavailable ? String(localized: "照片暂时无法读取") : String(localized: "仅保存了曝光参数")).font(.caption) }
            } else { ProgressView() }
        }
        .task(id: shot.id) {
            guard shot.hasPhoto == true else { return }
            let result: CGImage?
            if highResolution {
                result = try? await store.hdImage(shot.id)
            } else {
                result = try? await store.image(shot.id, thumbnail: thumbnail)
            }
            guard !Task.isCancelled else { return }
            image = result
            unavailable = result == nil
        }
    }
}

private struct ReadingDetail: View {
    let shot: FrameRecord
    @ObservedObject var history: ReadingHistory
    @Environment(\.dismiss) private var dismiss
    @State private var roll = ""
    @State private var label = ""
    @State private var comparing: FilmScan?
    @State private var scans: [FilmScan] = []
    @State private var saveFailed = false
    @State private var highResolution = false

    var body: some View {
        Form {
            Section {
                if let hd = shot.hdPhoto {
                    Picker("查看照片", selection: $highResolution) {
                        Text("测光静帧").tag(false)
                        Text("高清照片").tag(true)
                    }
                    .pickerStyle(.segmented)
                    Text(String(format: NSLocalizedString("高清 %d × %d · 相对静帧 %+.0f ms", comment: ""), locale: .current, hd.width, hd.height, hd.deltaSeconds * 1000))
                        .font(.caption.monospacedDigit()).foregroundStyle(MeterStyle.secondary)
                } else if shot.hdRequested == true {
                    Text("高清照片未保存，已保留测光静帧。").font(.caption)
                }
                ReadingImage(store: history.store, shot: shot, thumbnail: false, highResolution: highResolution)
                    .id(highResolution)
                Text(shot.settings).font(.headline.monospacedDigit())
                if let key = shot.simulationKey {
                    Text((key == "kodak_ektachrome_100" ? String(localized: "近似模拟 · ") : String(localized: "胶片模拟 · ")) + (FilmPreset.allPresets.first { $0.simulationProfile == key }?.name ?? key))
                        .foregroundStyle(MeterStyle.amber)
                    if let correction = shot.scanCorrection, correction != ScanCorrection() {
                        Text("冲扫校正 v\(correction.version) · \(correction.summary)").font(.caption)
                    }
                    if shot.filmGrain == true || shot.filmHalation == true {
                        Text([shot.filmGrain == true ? String(localized: "胶片颗粒") : nil, shot.filmHalation == true ? String(localized: "高光光晕") : nil]
                            .compactMap { $0 }.joined(separator: " · ")).font(.caption)
                    }
                } else if shot.hasPhoto == true {
                    Text("原色照片").foregroundStyle(MeterStyle.secondary)
                }
                if let gate = shot.filmGate {
                    Text(String(localized: "画幅 ") + gate + (shot.finderZoom.map { String(format: " · %.2f×", locale: .current, $0) } ?? ""))
                }
                Text(String(format: "EV100 %.1f   %+.1f EV   %d mm", locale: .current, shot.ev, shot.adjustment, shot.focalLength))
                if let nd = shot.ndStops {
                    Text(String(format: NSLocalizedString("ND %d 档 · 胶片补偿 +%.2f EV · %.2f 秒", comment: ""), locale: .current, nd, shot.filmCorrection ?? 0, shot.shutter))
                }
                if let distance = shot.distance { Text("对焦 \(DistanceDisplay().string(distance))") }
                Text(shot.date.formatted(date: .long, time: .standard)).font(.caption)
            }
            if let times = shot.sampledAt, let values = shot.sampledEVs,
               times.count == values.count, !times.isEmpty {
                Section("多点测光 · 采样顺序") {
                    ForEach(values.indices, id: \.self) { i in
                        LabeledContent(String(format: "%d · EV100 %.2f", locale: .current, i + 1, values[i])) {
                            Text(times[i], format: .dateTime.hour().minute().second().secondFraction(.fractional(2)))
                        }
                        .monospacedDigit()
                    }
                }
            }
            ScanSection(shot: shot, store: history.store, scans: $scans, comparing: $comparing).id(shot.id)
            Section("胶卷备注 · 选填") {
                TextField("卷名", text: $roll)
                TextField("底片张号，如 12A 或 18–20", text: $label)
                if let oldRoll = shot.roll, let oldNumber = shot.number {
                    Text("旧版自动编号 · 第 \(oldRoll) 卷 #\(oldNumber)").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle(shot.film)
        .fullScreenCover(item: $comparing) { scan in
            ScanHost(shot: shot, scans: scans, store: history.store, current: scan, highResolution: highResolution)
        }
        .task(id: shot.id) {
            if roll.isEmpty && label.isEmpty { roll = shot.rollName ?? ""; label = shot.frameLabel ?? "" }
        }
        .toolbar {
            Button("保存") {
                Task {
                    do {
                        _ = try await history.store.updateLabels(shot.id, rollName: roll, frameLabel: label)
                        await history.load()
                        dismiss()
                    } catch { saveFailed = true }
                }
            }
        }
        .alert("未能保存备注", isPresented: $saveFailed) { Button("好") {} }
    }
}
