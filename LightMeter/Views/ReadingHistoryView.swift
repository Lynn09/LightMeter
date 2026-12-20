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
        catch { errorMessage = "无法加载记录。请检查设备存储空间后重试。" }
    }

    func save(_ record: FrameRecord, photo: PreviewPhoto?) {
        guard !saving else { return }
        saving = true
        Task {
            defer { saving = false }
            do {
                _ = try await store.save(record, photo: photo)
                failed = nil
                await load()
            } catch {
                failed = (record, photo)
                errorMessage = "未能保存这次测光。请检查剩余空间后重试。"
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

    var body: some View {
        List {
            if history.records.isEmpty {
                Text("还没有测光记录。开启「测光并拍照」后，照片和参数会保存在这里。")
                    .foregroundStyle(.secondary)
            }
            ForEach(history.records) { shot in
                NavigationLink {
                    ReadingDetail(shot: shot, history: history)
                } label: {
                    HStack(spacing: 12) {
                        ReadingImage(store: history.store, shot: shot, thumbnail: true)
                            .frame(width: 64, height: 70)
                            .clipShape(RoundedRectangle(cornerRadius: 5))
                        VStack(alignment: .leading, spacing: 4) {
                            Text(shot.film).font(.headline)
                            Text(shot.settings).font(.subheadline.monospacedDigit())
                            Text(shot.date.formatted(date: .abbreviated, time: .standard))
                                .font(.caption).foregroundStyle(MeterStyle.secondary)
                            if !shot.caption.isEmpty { Text(shot.caption).font(.caption) }
                        }
                    }
                }
                .swipeActions {
                    Button("删除", role: .destructive) { removing = shot }
                }
            }
        }
        .navigationTitle("测光记录")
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
}

extension FrameRecord {
    var settings: String {
        "\(ExposureCalculator.formatAperture(aperture))    \(ExposureCalculator.formatShutterSpeed(shutter))    EI \(ei)"
    }
    var caption: String {
        [rollName, frameLabel.map { "#\($0)" }].compactMap { $0 }.joined(separator: " · ")
    }
}

private struct ReadingImage: View {
    let store: ReadingStore
    let shot: FrameRecord
    let thumbnail: Bool
    @State private var image: CGImage?
    @State private var unavailable = false

    var body: some View {
        Group {
            if let image {
                Image(decorative: image, scale: 1).resizable().aspectRatio(contentMode: thumbnail ? .fill : .fit)
            } else if shot.hasPhoto != true || unavailable {
                if thumbnail { Image(systemName: "lightmeter").foregroundStyle(MeterStyle.secondary) }
                else { Text(unavailable ? "照片暂时无法读取" : "仅保存了曝光参数").font(.caption) }
            } else { ProgressView() }
        }
        .task(id: shot.id) {
            guard shot.hasPhoto == true else { return }
            let result = try? await store.image(shot.id, thumbnail: thumbnail)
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

    var body: some View {
        Form {
            Section {
                ReadingImage(store: history.store, shot: shot, thumbnail: false)
                Text(shot.settings).font(.headline.monospacedDigit())
                if let key = shot.simulationKey {
                    Text((key == "kodak_ektachrome_100" ? "近似模拟 · " : "胶片模拟 · ") + (FilmPreset.allPresets.first { $0.simulationProfile == key }?.name ?? key))
                        .foregroundStyle(MeterStyle.amber)
                } else if shot.hasPhoto == true {
                    Text("原色照片").foregroundStyle(MeterStyle.secondary)
                }
                if let gate = shot.filmGate {
                    Text("画幅 " + gate + (shot.finderZoom.map { String(format: " · %.2f×", $0) } ?? ""))
                }
                Text(String(format: "EV100 %.1f   %+.1f EV   %d mm", shot.ev, shot.adjustment, shot.focalLength))
                if let nd = shot.ndStops {
                    Text(String(format: "ND %d 档 · 胶片补偿 +%.2f EV · %.2f 秒", nd, shot.filmCorrection ?? 0, shot.shutter))
                }
                if let distance = shot.distance { Text(String(format: "对焦 %.2f m", distance)) }
                Text(shot.date.formatted(date: .long, time: .standard)).font(.caption)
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
            ScanHost(shot: shot, scans: scans, store: history.store, current: scan)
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
