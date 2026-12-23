import SwiftUI
import Combine

// MARK: - Main Metering View

/// 主测光界面视图
/// 整合所有组件的完整测光界面
struct MainMeteringView: View {

    // MARK: - View Model

    @StateObject private var viewModel = MeteringViewModel(defaults: .standard)

    // MARK: - Camera Manager

    @StateObject private var coffee = CoffeeStore()
    @StateObject private var cameraManager = CameraManager()
    @StateObject private var shutterController = ShutterController()
    @State private var spotMeasurementTask: Task<Void, Never>?
    @State private var multiMeasurementTask: Task<Void, Never>?
    @Environment(\.scenePhase) private var scenePhase
    private let distanceClock = Timer.publish(every: 0.25, on: .main, in: .common).autoconnect()

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum Control { case film, aperture, shutter, finder }
    @State private var expandedControl: Control?

    private typealias Still = (frame: ZoneFrame, image: CGImage)
    @State private var zoneStill: Still?
    @State private var multiStill: Still?
    @State private var spotStill: Still?
    @State private var savedIDs: [ViewfinderMode: UUID] = [:]
    @StateObject private var history = ReadingHistory()
    @State private var showHistory = false
    @AppStorage("meter.hd") private var saveHD = false
    private var hdEnabled: Bool { saveHD && savePhoto }
    @AppStorage("meter.savePhoto") private var savePhoto = true
    private var frozen: Still? {
        switch viewModel.mode {
        case .metering: return multiStill
        case .spot: return spotStill
        case .zones: return zoneStill
        default: return nil
        }
    }
    @AppStorage("meter.simulationEnabled") private var simulationEnabled = true
    @AppStorage("meter.filmGrain") private var filmGrain = false
    @AppStorage("meter.filmHalation") private var filmHalation = false
    @AppStorage("meter.scanCorrections.v1") private var correctionData = Data()
    private var corrections: [String: ScanCorrection] {
        (try? JSONDecoder().decode([String: ScanCorrection].self, from: correctionData)) ?? [:]
    }

    private func scanCorrection(_ key: String) -> Binding<ScanCorrection> {
        Binding(get: { corrections[key] ?? ScanCorrection() }, set: { value in
            var profiles = corrections
            profiles[key] = value == ScanCorrection() ? nil : value
            if let data = try? JSONEncoder().encode(profiles) { correctionData = data }
        })
    }

    private var filmEffects: FilmEffects {
        FilmEffects(grain: filmGrain, halation: filmHalation, longEdgeMM: finder?.gate.dimensions.width ?? 36,
                    correction: simulationKey.flatMap { corrections[$0] } ?? ScanCorrection())
    }
    @State private var localProfiles: Set<String> = []
    private var simulationKey: String? {
        guard isMeteringMode, simulationEnabled, let key = viewModel.selectedFilm.simulationProfile,
              localProfiles.contains(key) else { return nil }
        return key
    }

    private func loadProfiles() async {
        #if DEBUG || SPEKTRAFILM_BETA
        let keys = FilmPreset.allPresets.compactMap(\.simulationProfile)
        localProfiles = await Task.detached(priority: .userInitiated) {
            Set(keys.filter { FilmRenderer.available($0) })
        }.value
        #endif
    }

    @State private var assistMode: PreviewAssist.Mode = .off
    @State private var showBulb = false
    @State private var showSettings = false
    @AppStorage("lens.mm") private var focalLength = 50
    @AppStorage("lens.circle") private var circle = 0.03

    @State private var selectedZone: Int?
    @Environment(\.verticalSizeClass) private var verticalSize
    private var compact: Bool { verticalSize == .compact }

    private var zoneMap: ZoneMap? {
        guard viewModel.mode == .zones else { return nil }
        let points = viewModel.meteringPoints
        let live = cameraManager.zoneReading
        return ZoneMap(divisions: viewModel.zoneDivisions,
                       offsets: points.isEmpty ? live.map(viewModel.liveZoneOffsets) ?? []
                           : points.map { ($0.zonePosition ?? 5) - 5 },
                       clipped: points.isEmpty ? live?.cells.map(\.isClipped) ?? [] : points.map(\.isClipped),
                       selected: selectedZone)
    }

    @AppStorage("finder.enabled") private var framing = false
    @AppStorage("finder.lens") private var preferredLens = ""
    private static let focalLengths = [21, 24, 28, 35, 40, 45, 50, 55, 75, 80, 85, 90, 105, 135, 150, 200]
    private var finderLocked: Bool {
        spotStill != nil || multiStill != nil || zoneStill != nil || !viewModel.meteringPoints.isEmpty ||
            history.saving || cameraManager.isMetering || shutterController.isAnimating
    }

    private var showMeteringBanner: Bool {
        guard isMeteringMode else { return false }
        if viewModel.mode == .spot {
            return shutterController.shouldShowSlowMeteringBanner(cameraIsMetering: cameraManager.isMetering)
        }
        return cameraManager.isMetering
    }
    private var gate: FilmGate {
        FilmGate.allCases.first { $0.dimensions.circle == circle } ?? .small
    }
    private var finder: FinderRequest? {
        framing && isMeteringMode ? FinderRequest(gate: gate, mm: focalLength, preferred: preferredLens) : nil
    }

    private var viewfinder: some View {
        VStack(spacing: 0) {
            TopToolbar(currentFilm: viewModel.selectedFilm,
                       calibration: viewModel.filmCalibration,
                       effectiveISO: viewModel.effectiveISO,
                       currentEV: viewModel.selectedPoint?.ev ?? viewModel.currentExposure.ev,
                       lockedDistance: cameraManager.rangefinder.isLocked ? cameraManager.rangefinder.meters : nil,
                       isExpanded: expandedControl == .film) {
                toggle(.film)
            }
            .opacity(isMeteringMode ? 1 : 0)
            .allowsHitTesting(isMeteringMode)
            .accessibilityHidden(!isMeteringMode)
            .overlay {
                if !isMeteringMode { Label("激光测距", systemImage: "ruler").font(.headline) }
            }

            FinderLayout(ratio: finder.map { CGFloat($0.gate.aspect(portrait: !compact)) }) {
                CameraPreviewView(
                    session: cameraManager.session,
                    meteringPoints: viewModel.meteringPoints,
                    selectedPointId: viewModel.selectedPointId,
                    onTap: { location in
                        if expandedControl == .finder { expandedControl = nil }
                        else { measure(at: location) }
                    },
                    onPointTap: { point in
                        guard !cameraManager.isMetering else { return }
                        expandedControl = nil
                        viewModel.selectPoint(id: point.id)
                    },
                    mode: viewModel.mode,
                    isDistanceLocked: cameraManager.rangefinder.isLocked,
                    cameraError: cameraManager.error?.localizedDescription,
                    onRetryCamera: {
                        cameraManager.stopSession()
                        Task {
                            await cameraManager.requestPermission()
                            if scenePhase != .background { cameraManager.startSession() }
                        }
                    },
                    isSessionRunning: cameraManager.isRunning,
                    previewRevision: cameraManager.previewRevision,
                    onPreviewStateChange: { cameraManager.previewDidChange($0) },
                    onPreviewLayerAvailable: { cameraManager.registerPreviewLayer($0) },
                    isMetering: isMeteringMode && cameraManager.isMetering,
                    showMeteringBanner: showMeteringBanner,
                    meteringMessage: isMeteringMode ? cameraManager.meteringMessage : nil,
                    previewCompensation: viewModel.previewCompensation,
                    assistDisplay: cameraManager.assistDisplay,
                    frozen: showingFrozen ? frozen : nil, assistMode: assistMode,
                    simulationKey: simulationKey, effects: filmEffects,
                    shutterController: viewModel.mode == .spot ? shutterController : nil,
                    reduceMotion: reduceMotion
                )
                .frame(maxHeight: .infinity)
                .overlay {
                    if let map = zoneMap, cameraManager.error == nil {
                        ZoneMeteringOverlay(divisions: viewModel.zoneDivisions, map: map,
                                            calibration: viewModel.filmCalibration) { index in
                            selectedZone = selectedZone == index ? nil : index
                            expandedControl = nil
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.black)
            .onAppear { updateAssist() }
            .onChange(of: needsZoneReading) { _ in updateZoneSampling() }
            .onChange(of: viewModel.zoneDivisions) { _ in selectedZone = nil; updateZoneSampling() }
            .onAppear { updateZoneSampling() }
            .task(id: scenePhase) {
                if scenePhase == .active { await loadProfiles() }
            }
            .onChange(of: filmEffects) { _ in updateAssist() }
            .onChange(of: simulationKey) { _ in updateAssist() }
            .onChange(of: assistMode) { _ in updateAssist() }
            .onChange(of: viewModel.previewCompensation) { _ in updateAssist() }
            .onChange(of: showingFrozen) { _ in updateAssist() }
            .onChange(of: isMeteringMode) { _ in updateAssist() }
            .overlay(alignment: .topLeading) {
                if isMeteringMode && expandedControl != .film && !showMeteringBanner && cameraManager.meteringMessage == nil {
                    HStack(alignment: .top) {
                        assistButton
                        Spacer()
                        if let profile = viewModel.selectedFilm.simulationProfile, localProfiles.contains(profile) {
                            Button { simulationEnabled.toggle() } label: {
                                Text(simulationEnabled ? (profile == "kodak_ektachrome_100" ? String(localized: "近似") : String(localized: "模拟")) : String(localized: "原色"))
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(simulationEnabled ? MeterStyle.paperWhite : MeterStyle.paper)
                                    .frame(width: 50, height: 32)
                                    .background(MeterStyle.glass, in: Capsule())
                                    .overlay {
                                        if simulationEnabled { Capsule().strokeBorder(MeterStyle.vermilion, lineWidth: 1) }
                                    }
                                    .frame(height: 44, alignment: .top)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("胶片模拟")
                            .accessibilityValue(simulationEnabled ? String(localized: "开启") : String(localized: "关闭"))
                            .accessibilityHint("切换原色与模拟预览，已保存照片保持不变")
                        }
                    }.padding(8)
                }
            }
            .overlay(alignment: .top) {
                if isMeteringMode && expandedControl == .film {
                    FilmSelectorView(selectedFilm: viewModel.selectedFilm) { film in
                        if film != viewModel.selectedFilm {
                            viewModel.selectFilm(film)
                        }
                        expandedControl = nil
                    }
                    .padding(.top, 6)
                    .background(MeterStyle.body)
                }
            }
            .overlay(alignment: .bottomLeading) {
                if isMeteringMode {
                    HStack(spacing: 2) {
                        if needsZoneReading {
                            Button(action: viewModel.cycleZoneDensity) {
                                Text("\(viewModel.zoneCount) 区")
                                    .font(.footnote.monospacedDigit().bold())
                                    .frame(minWidth: 52, minHeight: 44)
                            }
                            .accessibilityLabel("切换分区数量")
                            .accessibilityValue("\(viewModel.zoneCount) 区")
                        }
                        if !viewModel.meteringPoints.isEmpty {
                            Button { showBulb = true } label: {
                                Image(systemName: "timer").frame(width: 44, height: 44)
                            }
                            .disabled(cameraManager.isMetering || history.saving)
                            .accessibilityLabel("ND 与长曝光")
                            Button {
                                clearScene()
                            } label: {
                                Image(systemName: "arrow.counterclockwise").frame(width: 44, height: 44)
                            }
                            .accessibilityLabel("清空本张测光和测距")
                        }
                    }
                    .buttonStyle(.plain)
                    .background(MeterStyle.glass, in: Capsule())
                    .padding(8)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if isMeteringMode {
                    HStack(spacing: 0) {
                        methodButton(.spot, label: "单点测光", symbol: "circle.fill")
                        methodButton(.metering, label: "多点测光", symbol: "circle.grid.2x2.fill")
                        methodButton(.zones, label: "分区测光", symbol: "square.grid.3x3.fill")
                    }
                    .padding(2)
                    .background(MeterStyle.glass, in: Capsule())
                    .padding(8)
                }
            }
            .task {
                cameraManager.setFinder(finder, restart: false)
                await cameraManager.requestPermission()
                guard !Task.isCancelled else { return }
                // Initial appearance and permission sheets may still report .inactive.
                if scenePhase != .background { cameraManager.startSession() }
            }
            .onDisappear {
                // 停止相机会话并取消进行中的测光与快门动效
                cancelActiveMetering()
                cameraManager.stopSession()
            }

        }
    }

    private func tab(_ title: LocalizedStringKey, distance: Bool) -> some View {
        let active = distance == viewModel.showRangefinder
        return Button { viewModel.showRangefinder = distance } label: {
            Text(title)
                .font(.subheadline.weight(active ? .semibold : .regular))
                .frame(minWidth: MeterStyle.target, minHeight: MeterStyle.target)
                .foregroundStyle(active ? MeterStyle.paper : MeterStyle.secondary)
                .overlay(alignment: .bottom) {
                    if active { Capsule().fill(MeterStyle.vermilion).frame(width: 14, height: 2) }
                }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private var finderControls: some View {
        VStack(spacing: 4) {
            HStack(spacing: 0) {
                ForEach(FilmGate.allCases, id: \.self) { format in
                    let active = framing && gate == format
                    Button {
                        circle = format.dimensions.circle
                        framing = true
                    } label: {
                        VStack(spacing: 4) {
                            RoundedRectangle(cornerRadius: 2)
                                .stroke(active ? MeterStyle.vermilion : MeterStyle.secondary, lineWidth: 1.3)
                                .frame(width: 24, height: 24 * format.aspect(portrait: true))
                                .frame(height: 24)
                            Text(format.rawValue).font(MeterStyle.label)
                        }
                        .foregroundStyle(active ? MeterStyle.paperWhite : MeterStyle.secondary)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .contentShape(Rectangle())
                    }
                    .accessibilityLabel("画幅 \(format.rawValue)")
                    .accessibilityAddTraits(active ? .isSelected : [])
                }
            }
            MeterRule().padding(.horizontal, MeterStyle.inset)
            ExposureDial(values: Self.focalLengths.map(Double.init), selection: Double(focalLength),
                         format: { "\(Int($0)) mm" }, allowsAutomatic: false) { value in
                guard let value else { return }
                focalLength = Int(value)
                framing = true
            }
            HStack {
                Button("原生取景") { framing = false }
                    .foregroundStyle(framing ? MeterStyle.paper : MeterStyle.paperWhite)
                    .frame(minHeight: 44)
                    .overlay(alignment: .bottom) {
                        if !framing { Capsule().fill(MeterStyle.vermilion).frame(width: 14, height: 2).padding(.bottom, 6) }
                    }
                Spacer()
                if framing && !cameraManager.lenses.isEmpty {
                    Menu {
                        Picker("手机镜头", selection: $preferredLens) {
                            Text("自动").tag("")
                            ForEach(cameraManager.lenses) { lens in Text(lens.name).tag(lens.id) }
                        }
                    } label: {
                        Label(cameraManager.lenses.first { $0.id == preferredLens }?.name ?? String(localized: "自动"), systemImage: "camera")
                            .frame(minHeight: 44)
                    }
                    Spacer()
                }
                Button("完成") { expandedControl = nil }
                    .frame(minWidth: 44, minHeight: 44).foregroundStyle(MeterStyle.paperWhite)
            }
            .font(.subheadline.weight(.medium))
            .padding(.horizontal, MeterStyle.inset)
        }
        .buttonStyle(.plain)
        .disabled(finderLocked)
    }

    private var controls: some View {
        VStack(spacing: 0) {
            HStack(spacing: MeterStyle.gap) {
                tab("测光", distance: false)
                tab("测距", distance: true)
                Spacer()
                if isMeteringMode && selectedZone == nil {
                    Button { toggle(.finder) } label: {
                        HStack(spacing: 5) {
                            Image(systemName: expandedControl == .finder ? "chevron.down" : "viewfinder")
                                .foregroundStyle(expandedControl == .finder ? MeterStyle.vermilion : MeterStyle.paper)
                            if framing {
                                VStack(spacing: 1) {
                                    Text("\(gate.rawValue) · \(focalLength) mm")
                                    if !cameraManager.finderStatus.isEmpty {
                                        Text(cameraManager.finderStatus).foregroundStyle(MeterStyle.secondary)
                                    }
                                }
                            } else { Text("画幅") }
                        }
                        .font(MeterStyle.label).lineLimit(1).minimumScaleFactor(0.7)
                        .foregroundStyle(expandedControl == .finder ? MeterStyle.paperWhite : MeterStyle.paper)
                        .frame(minWidth: 48, minHeight: MeterStyle.target)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("画幅与焦距")
                    .accessibilityValue(framing ? String(localized: "\(gate.rawValue)，\(focalLength) mm") : String(localized: "原生取景"))
                    .accessibilityHint(finderLocked ? String(localized: "当前读数已锁定，清空后可调整") : String(localized: "展开或收起取景控件"))
                    .disabled(finderLocked)
                }
                if let map = zoneMap, let index = map.selected {
                    let cell = map.cells[index]
                    Button { selectedZone = nil } label: {
                        Text(map.title(cell) + String(format: "  %+.1f EV  ×", locale: .current, cell.offset))
                            .font(MeterStyle.label.monospacedDigit())
                            .lineLimit(1).minimumScaleFactor(0.7)
                            .foregroundStyle(map.tint(cell))
                            .frame(minHeight: MeterStyle.target)
                    }
                    .accessibilityHint("取消区域定位")
                }
                Button { showSettings = true } label: {
                    Image(systemName: "slider.horizontal.3")
                        .foregroundStyle(MeterStyle.paper)
                        .frame(width: MeterStyle.target, height: MeterStyle.target)
                }.accessibilityLabel("胶卷与器材")
            }
            .padding(.horizontal, 12)
            .onChange(of: viewModel.mode) { newMode in
                expandedControl = nil
                selectedZone = nil
                cancelActiveMetering()
                if newMode == .spot {
                    shutterController.syncExternalFrozen(spotStill != nil)
                }
            }
            if isMeteringMode {
                meteringControls
                    .opacity(expandedControl == .finder ? 0 : 1)
                    .allowsHitTesting(expandedControl != .finder)
                    .accessibilityHidden(expandedControl == .finder)
                    .overlay {
                        if expandedControl == .finder { finderControls }
                    }
            } else {
                meteringControls.hidden().overlay {
                    VStack(spacing: 12) {
                        DistanceControls(reading: cameraManager.rangefinder,
                                     status: cameraManager.hasPermission ? cameraManager.rangefinderStatus : String(localized: "需要相机权限"),
                                     isSupported: cameraManager.supportsLiDAR,
                                     onToggleLock: cameraManager.toggleDistanceLock)
                        depthReadout
                    }
                }
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    var body: some View {
        let layout = compact ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
        layout {
            viewfinder
            controls.frame(maxWidth: compact ? 342 : .infinity)
        }
        .foregroundStyle(MeterStyle.paper)
        .background(MeterStyle.body.ignoresSafeArea())
        .tint(MeterStyle.paperWhite)
        .onAppear {
            cameraManager.setHDEnabled(hdEnabled)
            shutterController.prepareHaptics()
            shutterController.syncExternalFrozen(spotStill != nil)
        }
        .onChange(of: hdEnabled) { cameraManager.setHDEnabled($0) }
        .onChange(of: spotStill != nil) { frozen in
            shutterController.syncExternalFrozen(frozen)
        }
        .onChange(of: cameraManager.isRunning) { running in
            if !running && (spotMeasurementTask != nil || shutterController.isBlockingTrigger) {
                cancelActiveMetering()
            }
        }
        .onChange(of: cameraManager.error != nil) { hasError in
            if hasError && (spotMeasurementTask != nil || shutterController.isBlockingTrigger) {
                cancelActiveMetering()
            }
        }
        .task { await history.load() }
        .onChange(of: finder) { request in
            cameraManager.setFinder(request, restart: scenePhase == .active)
        }
        .sheet(isPresented: $showHistory) {
            NavigationStack {
                ReadingHistoryView(history: history)
                    .toolbar { Button("完成") { showHistory = false } }
            }
        }
        .alert("测光记录", isPresented: Binding(
            get: { history.errorMessage != nil },
            set: { if !$0 { history.errorMessage = nil } })) {
                Button("重试") { history.retry() }
                Button("取消", role: .cancel) { history.discardFailure() }
            } message: { Text(history.errorMessage ?? "") }
        .sheet(isPresented: $showBulb) {
            let point = viewModel.selectedPoint?.exposureParams
            LongExposureView(film: viewModel.selectedFilm,
                             aperture: point?.aperture ?? viewModel.currentExposure.aperture,
                             base: point?.shutterSpeed ?? viewModel.currentExposure.shutterSpeed) { exposure in
                saveReading(bulb: exposure)
                clearScene()
                showBulb = false
            }
        }
        .sheet(isPresented: $showSettings) { settings }
        .onReceive(distanceClock) { _ in
            cameraManager.expireDistance()
            #if DEBUG
            cameraManager.diagnostics.tick(camera: cameraManager, model: viewModel, history: history)
            #endif
        }
        .onChange(of: scenePhase) { phase in
            if phase == .active {
                Task {
                    await cameraManager.requestPermission()
                    if scenePhase != .background { cameraManager.startSession() }
                }
            } else if phase == .background {
                cancelActiveMetering()
                cameraManager.stopSession()
            }
        }
    }

    private var showingFrozen: Bool {
        frozen != nil && !viewModel.meteringPoints.isEmpty
    }

    private func updateAssist() {
        cameraManager.configureSimulation(key: showingFrozen ? nil : simulationKey,
                                          compensation: viewModel.previewCompensation, effects: filmEffects)
        cameraManager.configureAssist(mode: isMeteringMode && !showingFrozen ? assistMode : .off,
                                      compensation: viewModel.previewCompensation)
    }

    private var assistButton: some View {
        Button {
            switch assistMode {
            case .off: assistMode = .warnings
            case .warnings: assistMode = .falseColor
            case .falseColor: assistMode = .off
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "circle.lefthalf.filled")
                    .foregroundStyle(assistMode == .off ? MeterStyle.paper : MeterStyle.vermilion)
                switch assistMode {
                case .off: Text("曝光辅助")
                case .warnings: Text("蓝 ≤5% · 斜纹 ≥95%")
                case .falseColor:
                    Text("暗")
                    HStack(spacing: 1) {
                        ForEach(PreviewAssist.palette, id: \.self) { rgba in
                            Color(red: Double(rgba >> 24) / 255,
                                  green: Double((rgba >> 16) & 255) / 255,
                                  blue: Double((rgba >> 8) & 255) / 255)
                                .frame(width: 9, height: 12)
                        }
                    }
                    Text("亮")
                }
            }
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background(MeterStyle.glass, in: Capsule())
            .frame(minHeight: 44, alignment: .top)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("曝光辅助")
        .accessibilityValue(assistMode.displayName)
        .accessibilityHint("依次切换明暗警示、假色分区和关闭")
    }

    private var isMeteringMode: Bool { !viewModel.showRangefinder }

    private func methodButton(_ method: ViewfinderMode, label: LocalizedStringKey, symbol: String) -> some View {
        let selected = viewModel.mode == method
        return Button {
            viewModel.mode = method
        } label: {
            ZStack {
                RoundedRectangle(cornerRadius: 3)
                    .strokeBorder(selected ? MeterStyle.vermilion : MeterStyle.paper, lineWidth: 1.5)
                    .frame(width: 24, height: 18)
                Image(systemName: symbol)
                    .font(.system(size: method == .spot ? 6 : 11, weight: .medium))
            }
            .foregroundStyle(selected ? MeterStyle.paperWhite : MeterStyle.paper)
            .frame(width: 44, height: 44)
            .background(MeterStyle.paper.opacity(selected ? 0.10 : 0), in: Capsule())
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var meteringControls: some View {
        VStack(spacing: 0) {
            Group {
                if history.saving {
                    Text("正在保存到本机…")
                } else if showingFrozen, let id = savedIDs[viewModel.mode],
                          let record = history.records.first(where: { $0.id == id }), record.hdRequested == true {
                    if let hd = record.hdPhoto {
                        Text(String(format: NSLocalizedString("已定格 · 高清 %d × %d · %+.0f ms", comment: ""), locale: .current, hd.width, hd.height, hd.deltaSeconds * 1000))
                    } else {
                        Text("已定格 · 高清不可用，已保留静帧")
                    }
                } else if let warning = viewModel.exposureWarning {
                    Label(warning, systemImage: "exclamationmark.triangle").foregroundStyle(MeterStyle.amber)
                } else if viewModel.activeMethod == .zones {
                    if let map = zoneMap, let selected = map.selected {
                        let cell = map.cells[selected]
                        Text(String(format: NSLocalizedString("%@ · 位置 %.1f 区 · 再点取消", comment: ""), locale: .current, cell.coordinate, 5 + cell.offset))
                    } else if !viewModel.meteringPoints.isEmpty {
                        Text("\(viewModel.zoneCount) 区已锁定 · ↓ 最暗　↑ 最亮 · 点格定位")
                    } else if cameraManager.zoneReading?.isStable == true {
                        let action = savePhoto
                            ? (simulationKey == nil ? String(localized: "锁定并保存原色照片") : String(localized: "锁定并保存模拟照片"))
                            : String(localized: "仅锁定读数与画面")
                        Text("\(viewModel.zoneCount) 区估算 · \(action)")
                    } else {
                        Text("等待曝光稳定 · 请保持取景")
                    }
                } else if viewModel.meteringPoints.isEmpty {
                    Text(viewModel.activeMethod == .spot
                         ? (savePhoto ? (simulationKey == nil ? String(localized: "中央测光并拍照 · 原色预览") : String(localized: "中央测光并拍照 · 胶片模拟")) : String(localized: "仅测光 · 瞄准中央方框")) : String(localized: "轻点画面添加测光点"))
                } else if multiStill != nil && viewModel.mode == .metering {
                    Text("构图已定格 · 点左下方继续取景")
                } else if spotStill != nil && viewModel.mode == .spot {
                    Text("已定格 · 点击中央键继续取景")
                } else if let low = viewModel.meteringPoints.map(\.ev).min(),
                          let high = viewModel.meteringPoints.map(\.ev).max(), high > low {
                    Text(String(format: NSLocalizedString("亮度跨度 %.1f EV", comment: ""), locale: .current, high - low))
                } else {
                    Text("滑动分区尺补偿 · 双击归零")
                }
            }
            .font(MeterStyle.label).foregroundStyle(MeterStyle.secondary)
            .lineLimit(1).minimumScaleFactor(0.75)
            .padding(.horizontal, MeterStyle.gap)
            .frame(height: compact ? 20 : 28)
            ZStack {
                if expandedControl == .aperture {
                    ExposureDial(values: viewModel.apertures, selection: viewModel.lockedAperture,
                                 format: ExposureCalculator.formatAperture) { value in
                        if let value { viewModel.lockAperture(value) }
                        else { viewModel.unlockAperture() }
                    }
                } else if expandedControl == .shutter {
                    ExposureDial(values: viewModel.shutters, selection: viewModel.lockedShutter,
                                 format: ExposureCalculator.formatShutterSpeed) { value in
                        if let value { viewModel.lockShutter(value) }
                        else { viewModel.unlockShutter() }
                    }
                } else {
                    TimelineView(.animation(paused: !(viewModel.activeMethod == .spot && shutterController.needsFrames))) { _ in
                        let kick = viewModel.activeMethod == .spot
                            ? CGFloat(shutterController.frame(cameraIsMetering: cameraManager.isMetering,
                                                              reduceMotion: reduceMotion).pointerKick)
                            : 0
                        ZoneScaleView(
                            minZone: viewModel.filmCalibration.minZone,
                            maxZone: viewModel.filmCalibration.maxZone,
                            meteringPoints: viewModel.meteringPoints,
                            map: zoneMap,
                            compensation: viewModel.previewCompensation,
                            step: viewModel.fullStops ? 1 : 1.0 / 3,
                            pointerKick: kick,
                            onShutterOffsetChange: { offset in
                                viewModel.updateShutterDragOffset(offset)
                            },
                            onShutterOffsetEnd: { offset in
                                viewModel.endShutterDragWithOffset(offset)
                            },
                            onReset: viewModel.resetShutterOffset
                        )
                    }
                    .padding(.horizontal, 16)
                    .transition(.opacity)
                }
            }
            .frame(height: zoneMap == nil ? 60 : 78)
            .animation(reduceMotion ? nil : MeterStyle.settle, value: expandedControl)
            TimelineView(.animation(paused: !(viewModel.activeMethod == .spot && shutterController.needsFrames))) { _ in
                let frame = viewModel.activeMethod == .spot
                    ? shutterController.frame(cameraIsMetering: cameraManager.isMetering, reduceMotion: reduceMotion)
                    : nil
                ExposureInfoView(viewModel: viewModel, onApertureTap: { toggle(.aperture) },
                                 onShutterTap: { toggle(.shutter) },
                                 shutterHighlight: frame?.readoutBright ?? 0,
                                 shutterDetentY: CGFloat(frame?.readoutShift ?? 0))
            }
            actionBar
                .frame(height: compact ? 62 : 68)
                .padding(.horizontal, 18)
        }
    }

    @ViewBuilder private var actionBar: some View {
        if let point = viewModel.selectedPoint {
            PointEditMenuView(viewModel: viewModel, point: point, cameraManager: cameraManager)
                .font(.footnote).id(point.id)
        } else {
            ZStack {
                HStack {
                    Button {
                        if viewModel.mode == .metering && !viewModel.meteringPoints.isEmpty {
                            if multiStill != nil {
                                multiStill = nil
                                savedIDs[.metering] = nil
                                viewModel.meteringPoints.removeAll()
                                viewModel.resetToAutoExposure()
                            } else if savePhoto {
                                captureMultiPoint()
                            } else {
                                saveReading()
                                clearScene()
                            }
                        } else {
                            showHistory = true
                        }
                    } label: {
                        VStack(spacing: 2) {
                            if viewModel.mode == .metering && !viewModel.meteringPoints.isEmpty {
                                Image(systemName: multiStill != nil ? "play.fill" : savePhoto ? "camera.fill" : "tray.and.arrow.down")
                                Text(multiStill != nil ? String(localized: "继续取景") : savePhoto ? String(localized: "测光并拍照") : String(localized: "保存参数")).font(.caption).lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: 80)
                            } else {
                                Image(systemName: "photo.stack")
                                Text("测光记录").font(.caption)
                            }
                        }
                        .frame(minWidth: 60, minHeight: 44)
                    }
                    .disabled(history.saving || cameraManager.isMetering)
                    Spacer()
                    Button(action: viewModel.resetShutterOffset) {
                        Text(String(format: "%+.1f EV", locale: .current, viewModel.previewCompensation))
                            .font(.subheadline.monospacedDigit()).frame(minHeight: 44)
                    }
                    .accessibilityLabel("曝光补偿归零")
                }
                if viewModel.activeMethod == .spot {
                    MechanicalShutterButton(
                        controller: shutterController,
                        isFrozen: spotStill != nil,
                        isMetering: cameraManager.isMetering,
                        isDisabled: (!cameraManager.isRunning && spotStill == nil)
                            || cameraManager.isMetering
                            || history.saving
                            || shutterController.isBlockingTrigger,
                        savePhoto: savePhoto,
                        reduceMotion: reduceMotion,
                        onTrigger: triggerSpotShutter,
                        onResume: resumeSpotFromFrozen
                    )
                } else if viewModel.activeMethod == .zones {
                    zoneActions
                } else {
                    Menu {
                        Picker("曝光策略", selection: $viewModel.strategy) {
                            ForEach(ExposureStrategy.allCases, id: \.self) { Text($0.displayName).tag($0) }
                        }
                    } label: {
                        Text("\(viewModel.strategy.displayName) · \(viewModel.meteringPoints.count) 点 ⌄")
                            .font(.subheadline).lineLimit(1).minimumScaleFactor(0.7)
                            .frame(maxWidth: 124, minHeight: 44)
                    }
                    .disabled(cameraManager.isMetering || multiStill != nil)
                }
            }
            .buttonStyle(.plain)
        }
    }

    private func updateZoneSampling() {
        cameraManager.setZoneMeteringEnabled(needsZoneReading, divisions: viewModel.zoneDivisions)
    }

    private var needsZoneReading: Bool {
        viewModel.mode == .zones && viewModel.meteringPoints.isEmpty
    }

    private var zoneActions: some View {
        HStack(spacing: 4) {
            Button {
                if needsZoneReading {
                    guard let capture = cameraManager.captureZones() else { return }
                    viewModel.lockZones(capture.frame.reading)
                    guard !viewModel.meteringPoints.isEmpty else { return }
                    zoneStill = capture
                    if savePhoto { saveReading(still: capture) }
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                } else {
                    selectedZone = nil
                    zoneStill = nil
                    savedIDs[.zones] = nil
                    viewModel.unlockZones()
                }
            } label: {
                Image(systemName: needsZoneReading ? "lock.open" : "lock.fill")
                    .foregroundStyle(needsZoneReading ? MeterStyle.paper : MeterStyle.vermilion)
                    .frame(width: 44, height: 44)
                    .background(.white.opacity(0.12), in: Circle())
            }
            .accessibilityLabel(needsZoneReading ? String(localized: "锁定分区读数") : String(localized: "恢复实时分区测光"))
            .disabled(history.saving || (needsZoneReading && cameraManager.zoneReading?.isStable != true))
            Button {
                let strategies = ExposureStrategy.allCases
                let next = (strategies.firstIndex(of: viewModel.strategy) ?? 0) + 1
                viewModel.strategy = strategies[next % strategies.count]
            } label: {
                Text(viewModel.strategy.displayName)
                    .font(.footnote)
                    .lineLimit(1).minimumScaleFactor(0.7).frame(minWidth: 48, maxWidth: 80, minHeight: 44)
            }
            .accessibilityLabel("切换曝光策略")
            .accessibilityValue(viewModel.strategy.displayName)
        }
    }

    private func clearScene() {
        selectedZone = nil
        spotStill = nil
        zoneStill = nil
        multiStill = nil
        savedIDs.removeAll()
        cancelActiveMetering(clearFrozen: true)
        if cameraManager.rangefinder.isLocked { cameraManager.toggleDistanceLock() }
        expandedControl = nil
        viewModel.newFrame()
    }

    private var settings: some View {
        NavigationStack {
            Form {
                Section {
                    NavigationLink { ReadingHistoryView(history: history) } label: {
                        Label("测光记录", systemImage: "clock")
                    }
                    NavigationLink { StorageUsageView(history: history) } label: {
                        Label("存储空间", systemImage: "internaldrive")
                    }
                    Toggle("测光并拍照", isOn: $savePhoto)
                    if savePhoto {
                        Toggle("另存高清照片", isOn: $saveHD)
                    }
                } footer: {
                    if hdEnabled {
                        Text("额外拍摄一张高清照片，时刻、构图和色调可能略有差异。需要更多存储和处理时间。当前镜头不支持时仅保留静帧，可尝试切换到手机广角镜头。")
                    }
                    Text("单点测光或分区锁定时自动保存。多点测光时，选好构图后点「测光并拍照」保存一张。关闭后不留图，多点仍可保存参数。")
                }
                .meterSection()
                Section("胶片") {
                    HStack(spacing: 12) {
                        FilmMarkView(film: viewModel.selectedFilm).frame(width: 36, height: 46)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(viewModel.selectedFilm.name).font(.headline)
                            Text("ISO \(viewModel.selectedFilm.iso) · \(viewModel.filmCalibration.displayRange(for: viewModel.selectedFilm))")
                                .font(MeterStyle.label).foregroundStyle(MeterStyle.secondary)
                        }
                    }
                    #if DEBUG || SPEKTRAFILM_BETA
                    if let key = viewModel.selectedFilm.simulationProfile, localProfiles.contains(key) {
                        Toggle("胶片模拟", isOn: $simulationEnabled)
                        if simulationEnabled {
                            Toggle("胶片颗粒", isOn: $filmGrain)
                            Toggle("高光光晕", isOn: $filmHalation)
                            ScanCorrectionControls(value: scanCorrection(key))
                            Text("效果随画幅变化，未选画幅时按 135 模拟。只影响预览和新照片。")
                                .font(.caption).foregroundStyle(MeterStyle.secondary)
                        }
                        if key == "kodak_ektachrome_100" {
                            Text("近似 Ektachrome 100，未核实乳剂版本。").font(.caption)
                        }
                    } else {
                        Text(viewModel.selectedFilm.simulationProfile == nil ? String(localized: "此胶片暂用原色预览") : String(localized: "未加载本地色表 · 原色预览"))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    #endif
                    Picker("拍摄 EI", selection: Binding(get: { viewModel.effectiveISO }, set: viewModel.setEI)) {
                        ForEach([25, 32, 40, 50, 64, 80, 100, 125, 160, 200, 250, 320, 400, 500, 640, 800, 1000, 1250, 1600, 3200, 6400], id: \.self) {
                            Text(String($0)).tag($0)
                        }
                    }
                    if viewModel.effectiveISO != viewModel.selectedFilm.iso {
                        Button("恢复标称 ISO \(viewModel.selectedFilm.iso)") { viewModel.setEI(viewModel.selectedFilm.iso) }
                    }
                }
                .meterSection()
                FilmCalibrationView(film: viewModel.selectedFilm, calibration: $viewModel.filmCalibration)
                    .meterSection()
                Section("相机与镜头") {
                    Toggle("仅使用整档", isOn: Binding(get: { viewModel.fullStops }, set: viewModel.setFullStops))
                    Group {
                        Toggle("画幅预览", isOn: $framing)
                        Picker("胶片画幅", selection: $circle) {
                            ForEach(FilmGate.allCases, id: \.self) { format in
                                Text(format.rawValue).tag(format.dimensions.circle)
                            }
                        }
                        Picker("镜头焦距", selection: $focalLength) {
                            ForEach(Self.focalLengths, id: \.self) {
                                Text("\($0) mm").tag($0)
                            }
                        }
                        if framing {
                            Picker("手机镜头", selection: $preferredLens) {
                                Text("自动").tag("")
                                ForEach(cameraManager.lenses) { lens in Text(lens.name).tag(lens.id) }
                            }
                            let angles = gate.angles(mm: Double(focalLength), portrait: !compact)
                            Text(String(format: NSLocalizedString("目标视角 %.1f° × %.1f°", comment: ""), locale: .current, angles.horizontal, angles.vertical))
                            Text(cameraManager.finderStatus)
                        }
                    }
                    .disabled(finderLocked)
                    if spotStill != nil || multiStill != nil || zoneStill != nil || !viewModel.meteringPoints.isEmpty {
                        Button("清空当前测光并调整取景") { clearScene() }
                    }
                }
                .meterSection()
                Section("关于 latent") {
                    #if DEBUG
                    NavigationLink {
                        DiagnosticsView(session: cameraManager.diagnostics)
                    } label: {
                        Label("相机诊断", systemImage: "waveform.path.ecg")
                    }
                    #endif
                    NavigationLink("隐私与测试反馈") { FeedbackView() }
                    #if SPEKTRAFILM_BETA
                    NavigationLink("胶片模拟与许可") { FilmSimulationLicenseView() }
                    #endif
                    NavigationLink {
                        CoffeeSupportView(store: coffee)
                    } label: {
                        Label("请我喝杯咖啡", systemImage: "cup.and.saucer")
                    }
                }
                .meterSection()
            }
            .meterForm()
            .navigationTitle("胶卷与器材")
            .toolbar { Button("完成") { showSettings = false } }
        }
    }

    private var depthReadout: some View {
        VStack(spacing: 6) {
            Button("\(focalLength) mm · 设置镜头") { showSettings = true }
            if let meters = cameraManager.rangefinder.meters,
               let aperture = viewModel.lockedAperture ?? viewModel.selectedPoint?.exposureParams?.aperture ?? (viewModel.currentExposure.ev.isFinite ? viewModel.currentExposure.aperture : nil),
               let depth = ExposureCalculator.depthOfField(meters: meters, focalLength: Double(focalLength), aperture: aperture, circle: circle) {
                let display = DistanceDisplay()
                Text(String(format: NSLocalizedString("%@   景深 %@ – %@", comment: ""), ExposureCalculator.formatAperture(aperture), display.string(depth.near, includeUnit: false), display.string(depth.far)))
                Text("超焦距 \(display.string(depth.hyperfocal))").foregroundStyle(.secondary)
            } else {
                Text("测光或锁定光圈后，测距可查看景深").foregroundStyle(.secondary)
            }
        }
        .font(.footnote.monospacedDigit())
    }

    // MARK: - Actions

    private func saveReading(still: Still? = nil, bulb: LongExposure? = nil) {
        let mode = viewModel.mode
        let previous = bulb == nil ? nil : savedIDs[mode]
        guard var record = viewModel.makeRecord(
            distance: cameraManager.rangefinder.isLocked ? cameraManager.rangefinder.meters : nil,
            focalLength: focalLength, bulb: bulb,
            date: still?.frame.capturedAt ?? frozen?.frame.capturedAt ?? Date(),
            id: previous ?? UUID()) else { return }
        let photo = still.map {
            PreviewPhoto(source: $0.image, viewToSensor: $0.frame.viewToSensor,
                         compensation: viewModel.previewCompensation, simulationKey: simulationKey,
                         effects: filmEffects)
        }
        record.filmGate = finder?.gate.rawValue
        record.finderZoom = finder == nil ? nil : cameraManager.finderZoom
        if let crop = (still ?? frozen)?.frame.viewToSensor {
            record.sensorTransform = [crop.a, crop.b, crop.c, crop.d, crop.tx, crop.ty]
        }
        record.presentationTime = (still ?? frozen)?.frame.presentationTime
        record.sessionGeneration = (still ?? frozen)?.frame.sessionGeneration
        if still != nil { savedIDs[mode] = record.id }
        if let frame = still?.frame, hdEnabled, !history.saving {
            record.hdRequested = true
            let capture = Task { await cameraManager.captureHD(for: frame) }
            history.save(record, photo: photo, hd: capture)
        } else {
            history.save(record, photo: photo)
        }
    }

    private func captureMultiPoint() {
        Task {
            guard viewModel.mode == .metering, multiStill == nil, !history.saving,
                  !viewModel.meteringPoints.isEmpty, let capture = await cameraManager.captureComposition(),
                  viewModel.mode == .metering, scenePhase == .active, !viewModel.meteringPoints.isEmpty else { return }
            multiStill = capture
            saveReading(still: capture)
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        }
    }

    private func cancelActiveMetering(clearFrozen: Bool = false) {
        spotMeasurementTask?.cancel()
        spotMeasurementTask = nil
        multiMeasurementTask?.cancel()
        multiMeasurementTask = nil
        cameraManager.cancelMetering()
        shutterController.cancel(clearFrozen: clearFrozen)
    }

    private func resumeSpotFromFrozen() {
        guard spotStill != nil,
              shutterController.resumeFromFrozen(historySaving: history.saving,
                                                 cameraIsMetering: cameraManager.isMetering) else { return }
        spotStill = nil
        savedIDs[.spot] = nil
        viewModel.meteringPoints.removeAll()
        viewModel.resetToAutoExposure()
    }

    /// Single valid spot-shutter event: starts the 0.75x mechanical motion AND real exposure
    /// measurement/calculation immediately in overlap, never waiting for animation completion.
    private func triggerSpotShutter() {
        guard !showingFrozen, spotStill == nil, viewModel.mode == .spot,
              viewModel.canAddMeteringPoint, !cameraManager.isMetering, !history.saving,
              scenePhase != .background else { return }

        let currentReduceMotion = reduceMotion
        guard let token = shutterController.beginShot(
            cameraReady: cameraManager.isRunning,
            historySaving: history.saving,
            inSpotMode: viewModel.mode == .spot,
            reduceMotion: currentReduceMotion
        ) else { return }

        let includePhoto = savePhoto
        let center = CGPoint(x: 0.5, y: 0.5)
        spotMeasurementTask?.cancel()
        spotMeasurementTask = Task { @MainActor in
            defer {
                if shutterController.isCurrentShot(token) {
                    shutterController.completeMeasurement(
                        token: token,
                        succeeded: false,
                        frozeFrame: false,
                        reduceMotion: currentReduceMotion
                    )
                }
                if !shutterController.isMeasuring {
                    spotMeasurementTask = nil
                }
            }

            let reading: CameraMeteringReading?
            var still: Still?
            if includePhoto {
                if let capture = await cameraManager.meterWithFrame(at: center) {
                    reading = capture.reading
                    still = (capture.frame, capture.image)
                } else {
                    reading = nil
                }
            } else {
                reading = await cameraManager.meter(at: center)
            }

            guard !Task.isCancelled, shutterController.isCurrentShot(token) else { return }
            guard viewModel.mode == .spot, scenePhase != .background else {
                shutterController.cancel()
                return
            }

            guard let reading else {
                shutterController.completeMeasurement(
                    token: token,
                    succeeded: false,
                    frozeFrame: false,
                    reduceMotion: currentReduceMotion
                )
                return
            }

            // Commit immediately upon convergence without delaying for the shutter rebound.
            viewModel.addMeteringPoint(x: center.x, y: center.y, ev100: reading.ev100,
                                       rawEV100: reading.rawEV100, cameraID: reading.cameraID,
                                       sampledAt: reading.capturedAt)
            if let still {
                spotStill = still
                saveReading(still: still)
            }
            shutterController.completeMeasurement(
                token: token,
                succeeded: true,
                frozeFrame: still != nil,
                reduceMotion: currentReduceMotion
            )
        }
    }

    private func measure(at location: CGPoint) {
        guard !showingFrozen, viewModel.canAddMeteringPoint, !cameraManager.isMetering, !history.saving else { return }
        let mode = viewModel.mode
        let includePhoto = mode == .spot && savePhoto
        multiMeasurementTask?.cancel()
        multiMeasurementTask = Task { @MainActor in
            defer { multiMeasurementTask = nil }
            let reading: CameraMeteringReading
            var still: Still?
            if includePhoto {
                guard let capture = await cameraManager.meterWithFrame(at: location) else { return }
                reading = capture.reading
                still = (capture.frame, capture.image)
            } else {
                guard let result = await cameraManager.meter(at: location) else { return }
                reading = result
            }
            guard !Task.isCancelled, viewModel.mode == mode, scenePhase != .background else { return }
            viewModel.addMeteringPoint(x: location.x, y: location.y, ev100: reading.ev100,
                                       rawEV100: reading.rawEV100, cameraID: reading.cameraID,
                                       sampledAt: reading.capturedAt)
            if let still {
                spotStill = still
                saveReading(still: still)
            }
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        }
    }

    private func toggle(_ control: Control) {
        expandedControl = expandedControl == control ? nil : control
    }
}

private struct ScanCorrectionControls: View {
    @Binding var value: ScanCorrection

    var body: some View {
        DisclosureGroup("个人冲扫校正") {
            Stepper("冷暖  \(value.warmth)", value: $value.warmth, in: -10...10)
            Stepper("色调  \(value.tint)", value: $value.tint, in: -10...10)
            Stepper("饱和度  \(value.saturation)", value: $value.saturation, in: -10...10)
            Text("仅用于当前胶片。冷暖正值偏暖，色调正值偏洋红、负值偏绿。不会改变测光读数。")
                .font(.caption).foregroundStyle(MeterStyle.secondary)
            Button("重置此胶片的冲扫校正") { value = ScanCorrection() }
                .disabled(value == ScanCorrection())
        }
    }
}

private struct FeedbackView: View {
    @State private var copied = false

    private var version: String {
        let info = Bundle.main.infoDictionary
        let release = info?["CFBundleShortVersionString"] as? String ?? "—"
        let build = info?["CFBundleVersion"] as? String ?? "—"
        return "latent \(release) (\(build))"
    }

    var body: some View {
        List {
            Section("测试反馈") {
                Text(version)
                Text("在 TestFlight 中打开 latent，选择发送反馈。可粘贴下方模板，补充复现步骤。提交前请检查截图中是否有私人信息。")
                Button {
                    UIPasteboard.general.setItems([["public.utf8-plain-text": String(localized: """
                    \(version)
                    iPhone 型号与 iOS 版本：
                    测光模式、胶片和 EI：
                    测光并拍照是否开启：
                    冲扫问题（可选）请注明格式、张数和出错步骤（导入、对齐或删除）：
                    操作步骤：
                    预期结果：
                    实际结果：
                    对照测光表读数（可选）：
                    """)]], options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(600)])
                    copied = true
                } label: {
                    Label(copied ? String(localized: "已复制反馈模板") : String(localized: "复制反馈模板"), systemImage: "doc.on.doc")
                }
            }
            .meterSection()
            Section("隐私") {
                Text("相机画面和深度数据在设备上处理。开启「测光并拍照」后，单点测光、分区锁定或多点拍照会把取景照片存入 App。另存高清照片会额外保存一张照片及拍摄时间。关闭后仅测光。可在系统设置中关闭相机权限。")
                Text("冲扫对比只读取你在系统照片选择器中选中的图片。App 为每张图片保存一份本机 JPEG 副本，并单独保存你确认的对齐设置。")
                Text("左滑冲扫照片可移除该副本及其对齐设置。删除整条测光记录还会删除取景照片和所有关联副本。两种操作都不会改动相册原图。")
                Text("胶片标定、偏好和拍摄记录保存在本机。系统备份可能包含这些数据和照片，具体取决于设备设置。删除 App 会移除本机应用数据。latent 不上传照片或记录，也不进行广告追踪。")
                Text("复制模板只写入本机剪贴板，10 分钟后过期。只有你主动通过 TestFlight 提交反馈，开发者才会收到反馈内容。")
            }
            .meterSection()
        }
        .meterForm()
        .navigationTitle("隐私与测试反馈")
    }
}

#if SPEKTRAFILM_BETA
private struct FilmSimulationLicenseView: View {
    var body: some View {
        List {
            Section("实验性 Beta 范围") {
                Text("本 Beta 构建包含实验性本机 3D LUT 胶片色彩模拟、颗粒、高光光晕与个人冲扫校正。效果仅用于取景预览与新保存的照片，不改变测光读数。正式生产版本在取得完整分发授权前不包含该功能及色表资源。")
                Text("未内置色表的胶片（如 Velvia 50 及当前暂未纳入的 Ektachrome 100）保持原色预览。")
            }
            .meterSection()
            Section("来源与署名") {
                Text("胶片模拟 3D LUT 参考 Andrea Volpato 的 Spektrafilm（提交 3bb2c2d），由桌面脚本离线烘焙为 33³ sRGB 查表数据，未在 iOS 应用内复制或链接上游 GPLv3 Python 源码。")
                Text("上游胶片配置及派生 3D LUT 参考 CC BY-SA 4.0 许可条款与上游专门许可说明。外测或公开发布前须确认相应分发授权及署名义务。")
                if let repo = URL(string: "https://github.com/andreavolpato/spektrafilm") {
                    Link("上游项目：Spektrafilm", destination: repo)
                }
                if let license = URL(string: "https://creativecommons.org/licenses/by-sa/4.0/") {
                    Link("许可正文：CC BY-SA 4.0", destination: license)
                }
            }
            .meterSection()
        }
        .meterForm()
        .navigationTitle("胶片模拟与许可")
    }
}
#endif

private struct FinderLayout: Layout {
    let ratio: CGFloat?

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var size = bounds.size
        if let ratio {
            size.width = min(bounds.width, bounds.height * ratio)
            size.height = min(bounds.height, bounds.width / ratio)
        }
        for view in subviews {
            view.place(at: CGPoint(x: bounds.midX, y: bounds.midY), anchor: .center, proposal: ProposedViewSize(size))
        }
    }
}
