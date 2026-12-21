#if DEBUG
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class DiagnosticSession: ObservableObject {
    struct Row: Identifiable {
        let id: String
        let value: String
        init(_ label: String.LocalizationValue, _ value: String) {
            id = String(localized: label)
            self.value = value
        }
    }
    @Published private(set) var rows: [Row] = []
    @Published private(set) var recording = false
    @Published private(set) var count = 0
    var visible = false
    private var started = 0.0
    private var last = -Double.infinity
    private(set) var csv = ""

    func start() {
        clear()
        recording = true
        started = ProcessInfo.processInfo.systemUptime
        last = -.infinity
    }

    func stop() { recording = false }
    func clear() {
        stop()
        csv = ""
        count = 0
    }

    func tick(camera: CameraManager, model: MeteringViewModel, history: ReadingHistory) {
        guard visible || recording else { return }
        let now = ProcessInfo.processInfo.systemUptime
        guard now - last >= 0.95 else { return }
        last = now
        let stats = camera.metrics.snapshot(at: now)
        let angles = stats.angles(crop: camera.diagnosticCrop)
        let points = model.selectedPoint.map { [$0] } ?? model.meteringPoints
        let raw = points.compactMap(\.rawEV100)
        let exposure = model.currentExposure
        let live = model.mode == .zones && points.isEmpty ? camera.zoneReading : nil
        let measured = live?.ev100 ?? model.selectedPoint?.ev ?? exposure.ev
        let original = raw.count == points.count && !raw.isEmpty
            ? raw.reduce(0, +) / Double(raw.count) : live?.rawEV100
        let lastPhoto = history.records.first { $0.hdRequested == true }
        func number(_ value: Double?, _ digits: Int = 2) -> String {
            guard let value, value.isFinite else { return "—" }
            return String(format: "%.*f", locale: .current, digits, value)
        }
        let thermal: String
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: thermal = String(localized: "正常")
        case .fair: thermal = String(localized: "轻微升温")
        case .serious: thermal = String(localized: "较热")
        case .critical: thermal = String(localized: "严重过热")
        @unknown default: thermal = String(localized: "未知")
        }
        let mode: String
        switch model.mode {
        case .spot: mode = String(localized: "单点测光")
        case .metering: mode = String(localized: "多点测光")
        case .zones: mode = String(localized: "分区测光")
        case .rangefinder: mode = String(localized: "测距")
        }
        rows = [
            Row("相机", camera.isRunning ? String(localized: "运行中") : String(localized: "未运行")),
            Row("手机镜头", camera.isRunning ? stats.lens : "—"),
            Row("视频分辨率", camera.isRunning && stats.width > 0 ? "\(stats.width) × \(stats.height)" : "—"),
            Row("变焦倍数", camera.isRunning && stats.width > 0 ? number(stats.zoom) : "—"),
            Row("取景视角估算", camera.isRunning ? angles.map { number($0.0, 1) + "° × " + number($0.1, 1) + "°" } ?? "—" : "—"),
            Row("相机输入 FPS", number(stats.fps, 0)),
            Row("模拟渲染 FPS", number(stats.filmFPS, 0)),
            Row("平均渲染耗时 ms", number(stats.renderMS)),
            Row("系统热状态", thermal),
            Row("内存占用 MiB", number(Self.memory(), 1)),
            Row("测光模式", mode),
            Row("测点数", String(live?.cells.count ?? points.count)),
            Row("原始 EV100", number(original)),
            Row("校准后 EV100", number(measured)),
            Row("推荐 EV100", number(points.isEmpty ? nil : measured - exposure.adjustment)),
            Row("最近高清尺寸", lastPhoto?.hdPhoto.map { "\($0.width) × \($0.height)" } ?? (lastPhoto == nil ? "—" : String(localized: "已回退"))),
            Row("相对静帧时差 ms", number(lastPhoto?.hdPhoto.map { $0.deltaSeconds * 1000 }, 1))
        ]
        guard recording else { return }
        if csv.isEmpty { csv = ([String(localized: "经过秒数")] + rows.map(\.id)).map(Self.field).joined(separator: ",") + "\n" }
        csv += ([number(now - started)] + rows.map(\.value)).map(Self.field).joined(separator: ",") + "\n"
        count += 1
        if now - started >= 600 || count >= 650 { stop() }
    }

    private static func field(_ value: String) -> String {
        "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    private static func memory() -> Double? {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: info) / MemoryLayout<integer_t>.stride)
        let capacity = Int(count)
        let status = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: capacity) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return status == KERN_SUCCESS ? Double(info.phys_footprint) / 1048576 : nil
    }
}

private struct DiagnosticReport: FileDocument {
    static var readableContentTypes: [UTType] { [.commaSeparatedText] }
    let data: Data
    init(_ csv: String) { data = Data(("\u{feff}" + csv).utf8) }
    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

struct DiagnosticsView: View {
    @ObservedObject var session: DiagnosticSession
    @State private var report: DiagnosticReport?
    @State private var exporting = false
    @State private var failed = false

    var body: some View {
        Form {
            Section {
                Button(session.recording ? String(localized: "停止记录") : String(localized: "开始记录")) {
                    if session.recording { session.stop() } else { session.start() }
                }
                if session.count > 0 {
                    LabeledContent("样本数", value: String(session.count))
                    Button("导出 CSV 报告") {
                        report = DiagnosticReport(session.csv)
                        exporting = true
                    }
                    Button("清空记录", role: .destructive) { session.clear() }
                }
            } footer: {
                Text("每秒采样一次。返回取景后继续，最长 10 分钟。重新开始会清空上次样本。报告不含照片、备注或设备编号，仅手动导出。")
            }.meterSection()
            Section {
                ForEach(session.rows) { row in
                    LabeledContent(row.id, value: row.value).monospacedDigit()
                }
            } footer: {
                Text("帧率统计最近一秒的相机输入和胶片模拟输出。渲染耗时含转图和主线程等待。推荐值包含曝光策略和补偿。静帧时差取自最近一次请求高清的记录。")
            }.meterSection()
        }
        .meterForm()
        .navigationTitle("相机诊断")
        .onAppear { session.visible = true }
        .onDisappear { session.visible = false }
        .fileExporter(isPresented: $exporting, document: report, contentType: .commaSeparatedText,
                      defaultFilename: "LightMeter-Diagnostics") { result in
            if case .failure = result { failed = true }
        }
        .alert("无法导出报告", isPresented: $failed) { Button("好") {} }
    }
}
#endif
