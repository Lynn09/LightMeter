import SwiftUI
import PhotosUI

struct ScanSection: View {
    let shot: FrameRecord
    let store: ReadingStore
    @Binding var scans: [FilmScan]
    @Binding var comparing: FilmScan?
    @State private var selection: [PhotosPickerItem] = []
    @State private var removing: FilmScan?
    @State private var message: String?
    @State private var importing = false

    var body: some View {
        Section {
            PhotosPicker(selection: $selection, selectionBehavior: .ordered, matching: .images) {
                Label("导入冲扫照片", systemImage: "photo.badge.plus")
            }.disabled(importing)
            if importing { ProgressView("正在导入…") }
            ForEach(Array(scans.enumerated()), id: \.element.id) { index, scan in
                Button { comparing = scan } label: {
                    HStack {
                        Text("冲扫 #\(index + 1)")
                        Spacer()
                        Text(ByteCountFormatter.string(fromByteCount: scan.bytes, countStyle: .file))
                            .font(.caption).foregroundStyle(.secondary)
                        Image(systemName: shot.hasPhoto == true ? "rectangle.split.2x1" : "photo")
                    }
                }
                .swipeActions {
                    Button("移除", role: .destructive) { removing = scan }
                }
            }
        } header: {
            Text("冲扫与对比")
        } footer: {
            Text("可多选。仅在本机保存长边最多 4096 像素的 JPEG 副本。左滑移除，不影响相册原图。")
        }
        .task(id: shot.id) { await reload() }
        .onChange(of: selection) { items in
            guard !items.isEmpty else { return }
            importing = true
            let target = shot.id
            Task {
                var failed = [String]()
                for (i, item) in items.enumerated() {
                    do {
                        guard let data = try await item.loadTransferable(type: Data.self) else {
                            throw CocoaError(.fileReadUnknown)
                        }
                        _ = try await store.importScan(target, data: data)
                    } catch { failed.append(String(i + 1)) }
                }
                await reload()
                selection = []
                importing = false
                if !failed.isEmpty {
                    let items = ListFormatter.localizedString(byJoining: failed)
                    message = String(localized: "第 \(items) 张导入失败。请检查照片格式和剩余空间。")
                }
            }
        }
        .confirmationDialog("移除这张冲扫副本及其对齐设置？", isPresented: Binding(
            get: { removing != nil }, set: { if !$0 { removing = nil } }),
            titleVisibility: .visible, presenting: removing) { scan in
            Button("移除本机副本", role: .destructive) {
                Task {
                    do { try await store.removeScan(shot.id, scan: scan.id); await reload() }
                    catch { message = String(localized: "移除失败，请重试。") }
                }
            }
        }
        .alert("冲扫照片", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("好") {}
        } message: { Text(message ?? "") }
    }

    private func reload() async {
        do { scans = try await store.scans(shot.id) }
        catch { message = String(localized: "无法读取冲扫列表。") }
    }
}

struct ScanHost: UIViewControllerRepresentable {
    let shot: FrameRecord
    let scans: [FilmScan]
    let store: ReadingStore
    let current: FilmScan
    let highResolution: Bool
    func makeUIViewController(context: Context) -> ScanController { ScanController(self) }
    func updateUIViewController(_ controller: ScanController, context: Context) {}
}

// Use a single, stable UIKit gesture surface for both split and alignment.
@MainActor final class ScanController: UIViewController {
    private let host: ScanHost
    private var scans: [FilmScan]
    private var index: Int
    private let canvas = UIView()
    private let film = UIImageView()
    private let phone = UIImageView()
    private let divider = UIView()
    private let mask = CALayer()
    private let crop = CALayer()
    private let picker = UIButton(type: .system)
    private let action = UIButton(type: .system)
    private let done = UIButton(type: .system)
    private let left = UIButton(type: .system)
    private let right = UIButton(type: .system)
    private let slider = UISlider()
    private let hint = UILabel()
    private var aligning = false
    private var draft = FilmScan.Alignment()
    private var start = FilmScan.Alignment()
    private var job: Task<Void, Never>?

    init(_ host: ScanHost) {
        self.host = host
        scans = host.scans
        index = host.scans.firstIndex { $0.id == host.current.id } ?? 0
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(MeterStyle.body)
        view.tintColor = UIColor(MeterStyle.amber)
        let info = UILabel()
        info.text = host.shot.film + " · " + host.shot.settings
        info.textAlignment = .center
        info.adjustsFontSizeToFitWidth = true
        hint.numberOfLines = 2
        for label in [info, hint] {
            label.textColor = UIColor(MeterStyle.paper)
            label.font = .monospacedDigitSystemFont(ofSize: 13, weight: .regular)
            label.textAlignment = .center
        }
        let header = UIStackView(arrangedSubviews: [picker, UIView(), action, done])
        let controls = UIStackView(arrangedSubviews: [left, slider, right])
        for row in [header, controls] {
            row.spacing = 14
            row.heightAnchor.constraint(equalToConstant: 44).isActive = true
        }
        let stack = UIStackView(arrangedSubviews: [header, info, canvas, controls, hint])
        stack.axis = .vertical
        stack.spacing = 8
        view.addSubview(stack)
        stack.translatesAutoresizingMaskIntoConstraints = false
        let margins = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: margins.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: margins.trailingAnchor, constant: -16),
            stack.topAnchor.constraint(equalTo: margins.topAnchor),
            stack.bottomAnchor.constraint(equalTo: margins.bottomAnchor, constant: -8)
        ])
        canvas.clipsToBounds = true
        canvas.backgroundColor = .black
        for image in [film, phone] {
            image.contentMode = .scaleAspectFit
            image.backgroundColor = .black
            canvas.addSubview(image)
        }
        mask.backgroundColor = UIColor.black.cgColor
        phone.layer.mask = mask
        crop.backgroundColor = UIColor.black.cgColor
        film.layer.mask = crop
        divider.backgroundColor = view.tintColor
        canvas.addSubview(divider)
        canvas.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(pan(_:))))
        slider.addTarget(self, action: #selector(changed), for: .valueChanged)
        picker.showsMenuAsPrimaryAction = true
        picker.menu = UIMenu(children: scans.indices.map { i in
            UIAction(title: String(localized: "冲扫 #\(i + 1)")) { [weak self] _ in self?.select(i) }
        })
        done.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            if self.aligning { self.mode(false) } else { self.dismiss(animated: true) }
        }, for: .touchUpInside)
        action.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            if self.aligning { self.save() } else { self.mode(true) }
        }, for: .touchUpInside)
        left.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            if self.aligning { self.draft = .init() }
            self.slider.value = 1
            self.changed()
        }, for: .touchUpInside)
        right.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            self.slider.value = self.aligning ? 1 : 0
            self.changed()
        }, for: .touchUpInside)
        select(index)
    }

    private func select(_ i: Int) {
        index = i
        picker.setTitle(String(localized: "冲扫 #\(i + 1) ▾"), for: .normal)
        film.image = nil
        phone.image = nil
        mode(false)
        hint.text = String(localized: "正在读取…")
        job?.cancel()
        let store = host.store, id = host.shot.id, scan = scans[i].id
        let hd = host.highResolution
        job = Task { [weak self] in
            let original: CGImage?
            if hd {
                original = try? await store.hdImage(id)
            } else {
                original = try? await store.image(id)
            }
            let copy = try? await store.scanImage(id, scan: scan)
            guard let self, !Task.isCancelled else { return }
            self.phone.image = original.map { UIImage(cgImage: $0) }
            self.film.image = copy.map { UIImage(cgImage: $0) }
            self.mode(false)
        }
    }

    private func mode(_ edit: Bool) {
        aligning = edit
        draft = scans[index].alignment
        let paired = phone.image != nil && film.image != nil
        picker.isEnabled = !edit
        action.isHidden = !paired
        slider.superview?.isHidden = !paired
        phone.isHidden = !paired
        phone.alpha = edit ? 0.5 : 1
        action.setTitle(edit ? String(localized: "保存对齐") : String(localized: "手动对齐"), for: .normal)
        done.setTitle(edit ? String(localized: "取消") : String(localized: "完成"), for: .normal)
        left.setTitle(edit ? String(localized: "重置") : host.highResolution ? String(localized: "高清") : String(localized: "手机"), for: .normal)
        right.setTitle(edit ? "1×" : String(localized: "冲扫"), for: .normal)
        slider.minimumValue = edit ? 0.5 : 0
        slider.maximumValue = edit ? 4 : 1
        slider.value = edit ? Float(draft.scale) : 0.5
        slider.accessibilityLabel = edit ? String(localized: "冲扫缩放") : String(localized: "对比分界")
        hint.text = edit ? String(localized: "拖动画面平移 · 滑动调节缩放") :
            (host.shot.simulationKey == nil ? String(localized: "左 · 手机原色     右 · 真实冲扫") : String(localized: "左 · 胶片模拟     右 · 真实冲扫"))
        if !paired { hint.text = film.image == nil ? String(localized: "冲扫读取失败") : String(localized: "仅显示冲扫") }
        update()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        update()
    }

    private var area: CGRect {
        guard let size = phone.image?.size, !phone.isHidden else { return canvas.bounds }
        let scale = min(canvas.bounds.width / size.width, canvas.bounds.height / size.height)
        let w = size.width * scale, h = size.height * scale
        return CGRect(x: (canvas.bounds.width - w) / 2, y: (canvas.bounds.height - h) / 2, width: w, height: h)
    }

    private func update() {
        let rect = area
        guard !rect.isEmpty else { return }
        phone.frame = rect
        let a = phone.isHidden ? FilmScan.Alignment() : draft
        film.frame = rect.insetBy(dx: rect.width * (1 - a.scale) / 2, dy: rect.height * (1 - a.scale) / 2)
            .offsetBy(dx: rect.width * a.x, dy: rect.height * a.y)
        let edge = rect.width * (aligning ? 1 : CGFloat(slider.value))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        crop.frame = rect.offsetBy(dx: -film.frame.minX, dy: -film.frame.minY)
        mask.frame = CGRect(x: 0, y: 0, width: edge, height: rect.height)
        CATransaction.commit()
        divider.frame = CGRect(x: rect.minX + edge, y: rect.minY, width: 1, height: rect.height)
        divider.isHidden = phone.isHidden || aligning || slider.value == 0 || slider.value == 1
    }

    @objc private func changed() {
        if aligning { draft.scale = Double(slider.value) }
        update()
    }

    @objc private func pan(_ gesture: UIPanGestureRecognizer) {
        let rect = area
        guard !phone.isHidden, !rect.isEmpty else { return }
        if aligning {
            if gesture.state == .began { start = draft }
            let d = gesture.translation(in: canvas)
            draft.x = min(1, max(-1, start.x + d.x / rect.width))
            draft.y = min(1, max(-1, start.y + d.y / rect.height))
        } else {
            slider.value = Float((gesture.location(in: canvas).x - rect.minX) / rect.width)
        }
        update()
    }

    private func save() {
        view.isUserInteractionEnabled = false
        Task {
            defer { view.isUserInteractionEnabled = true }
            do {
                try await host.store.align(host.shot.id, scan: scans[index].id, to: draft)
                scans[index].alignment = draft
                mode(false)
            } catch { hint.text = String(localized: "未能保存，请重试") }
        }
    }
}
