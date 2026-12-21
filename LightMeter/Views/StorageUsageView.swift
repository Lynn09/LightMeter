import SwiftUI

struct StorageUsageView: View {
    @ObservedObject var history: ReadingHistory
    @State private var usage: StorageUsage?
    @State private var confirming = false
    @State private var busy = false
    @State private var failure: String?
    @State private var cleared = false

    private struct Category: Identifiable {
        let id: String
        let count: Int?
        let bytes: Int64
        let color: Color
    }

    var body: some View {
        List {
            if let usage {
                breakdown(usage)
                Section {
                    Button {
                        confirming = true
                    } label: {
                        Label("清理缩略图缓存", systemImage: "arrow.triangle.2.circlepath")
                    }.disabled(busy || usage.cacheBytes == 0)
                    NavigationLink("管理测光记录") {
                        ReadingHistoryView(history: history)
                    }
                } footer: {
                    Text("缩略图会在查看记录时重新生成。要移除冲扫副本，请在记录详情里左滑对应照片。")
                }
                .meterSection()
            }
            if busy { ProgressView("正在更新…").meterSection() }
            if let failure {
                Section {
                    Text(failure)
                    Button("重试") { Task { await refresh() } }
                }.meterSection()
            }
        }
        .meterForm()
        .navigationTitle("存储空间")
        .task { await refresh() }
        .confirmationDialog("清理缩略图缓存？", isPresented: $confirming, titleVisibility: .visible) {
            Button("确认清理", role: .destructive) { Task { await refresh(clear: true) } }
            Button("取消", role: .cancel) {}
        } message: {
            Text("保留所有测光记录、取景照片和冲扫副本。")
        }
        .alert("缓存清理完成", isPresented: $cleared) {
            Button("好") {}
        } message: {
            if let usage, usage.cacheBytes > 0 {
                Text("仍有 \(size(usage.cacheBytes)) 缓存。无法从原图重建的缩略图会保留。")
            } else {
                Text("测光记录、取景照片和冲扫副本已保留。")
            }
        }
    }

    private func breakdown(_ usage: StorageUsage) -> some View {
        let categories = [
            Category(id: String(localized: "取景照片"), count: usage.photoCount, bytes: usage.photoBytes, color: MeterStyle.amber),
            Category(id: String(localized: "冲扫副本"), count: usage.scanCount, bytes: usage.scanBytes, color: MeterStyle.shadow),
            Category(id: String(localized: "缩略图缓存"), count: nil, bytes: usage.cacheBytes, color: MeterStyle.paper),
            Category(id: String(localized: "记录及其他"), count: nil, bytes: usage.otherBytes, color: MeterStyle.secondary)
        ]
        let total = categories.reduce(Int64.zero) { $0 + $1.bytes }
        return Section {
            VStack(alignment: .leading, spacing: 14) {
                Text(size(total)).font(MeterStyle.readout).foregroundStyle(MeterStyle.paper)
                GeometryReader { proxy in
                    HStack(spacing: 0) {
                        ForEach(categories) { item in
                            item.color.frame(width: proxy.size.width * CGFloat(item.bytes) / CGFloat(max(total, 1)))
                        }
                    }
                }
                .frame(height: 7).background(MeterStyle.line).clipShape(Capsule()).accessibilityHidden(true)
            }.padding(.vertical, 8)
            ForEach(categories) { item in
                HStack {
                    Circle().fill(item.color).frame(width: 8, height: 8)
                    Text(item.id)
                    if let count = item.count {
                        Text("\(count) 张").font(.caption).foregroundStyle(MeterStyle.secondary)
                    }
                    Spacer()
                    Text(size(item.bytes)).monospacedDigit()
                }.accessibilityElement(children: .combine)
            }
        } header: {
            Text("测光记录占用")
        } footer: {
            Text("按本机记录目录的文件大小统计，不含应用程序和滤镜。")
        }
        .meterSection()
    }

    private func size(_ bytes: Int64) -> String {
        bytes == 0 ? "0 KB" : ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    private func refresh(clear: Bool = false) async {
        guard !busy else { return }
        busy = true
        failure = nil
        defer { busy = false }
        do {
            if clear { try await history.store.clearThumbnailCache() }
            usage = try await history.store.storageUsage()
            cleared = clear
        } catch {
            failure = clear ? String(localized: "缓存未能全部清理，请重新检查用量。") : String(localized: "暂时无法读取存储用量。")
            usage = nil
        }
    }
}
