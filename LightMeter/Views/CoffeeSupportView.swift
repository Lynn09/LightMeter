import StoreKit
import SwiftUI

@MainActor
final class CoffeeStore: ObservableObject {
    private static let productID = "lightmeter.tip.coffee"

    enum State: Equatable {
        case idle, loading, unavailable, restricted, ready, buying, pending, thanks, failed, unverified
    }

    @Published private(set) var state: State = .idle
    private var product: Product?
    private var listener: Task<Void, Never>?
    private var finishing: Set<UInt64> = []

    var price: String? { product?.displayPrice }

    init() {
        listener = Task { [weak self] in
            for await result in StoreKit.Transaction.updates {
                guard !Task.isCancelled else { return }
                await self?.process(result)
            }
        }
        Task { [weak self] in
            for await result in StoreKit.Transaction.unfinished {
                await self?.process(result)
            }
        }
    }

    deinit { listener?.cancel() }

    func load() async {
        guard state != .loading, state != .buying, state != .pending, state != .unverified else { return }
        guard AppStore.canMakePayments else {
            state = .restricted
            return
        }
        state = .loading
        let products = try? await Product.products(for: [Self.productID])
        guard state == .loading else { return }
        product = products?.first { $0.id == Self.productID && $0.type == .consumable }
        state = product == nil ? .unavailable : .ready
    }

    func buy() async {
        guard state == .ready, let product else { return }
        guard AppStore.canMakePayments else {
            state = .restricted
            return
        }
        state = .buying
        do {
            let result = try await product.purchase()
            switch result {
            case .success(let verification): await process(verification)
            case .pending: if state == .buying { state = .pending }
            case .userCancelled: if state == .buying { state = .ready }
            @unknown default: if state == .buying { state = .failed }
            }
        } catch {
            if state == .buying { state = .failed }
        }
    }

    private func process(_ result: VerificationResult<StoreKit.Transaction>) async {
        guard result.unsafePayloadValue.productID == Self.productID else { return }
        guard case .verified(let transaction) = result, transaction.productType == .consumable else {
            state = .unverified
            return
        }
        guard finishing.insert(transaction.id).inserted else { return }
        defer { finishing.remove(transaction.id) }
        // A tip grants no entitlement. Only finish verified transactions for this product.
        if transaction.revocationDate == nil {
            state = .thanks
        }
        await transaction.finish()
    }
}

struct CoffeeSupportView: View {
    @ObservedObject var store: CoffeeStore

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 14) {
                    Image(systemName: "cup.and.saucer")
                        .font(.title).foregroundStyle(MeterStyle.amber)
                        .accessibilityHidden(true)
                    Text("如果它陪你拍下了喜欢的照片，欢迎请我喝杯咖啡。你的支持会用于维护和改进 LightMeter。")
                    Text("完全自愿，单次付款，不会续费。所有功能都可以免费使用。")
                        .font(.subheadline).foregroundStyle(MeterStyle.secondary)
                }
                .padding(.vertical, 12)
            }.meterSection()
            Section {
                switch store.state {
                case .idle, .loading:
                    ProgressView("正在获取价格…")
                case .ready:
                    if let price = store.price {
                        Button {
                            Task { await store.buy() }
                        } label: {
                            HStack {
                                Text("请我喝杯咖啡")
                                Spacer()
                                Text(price).monospacedDigit()
                            }.frame(minHeight: MeterStyle.target).contentShape(Rectangle())
                        }
                    }
                case .buying:
                    ProgressView("正在等待 App Store 确认…")
                case .pending:
                    Text("正在等待批准。你可以返回取景，无需重复付款。")
                case .thanks:
                    Label("谢谢你的咖啡，祝拍摄愉快。", systemImage: "checkmark.circle")
                        .foregroundStyle(MeterStyle.amber)
                case .unverified:
                    Text("暂时无法验证交易。请先查看 App Store 购买记录，避免重复付款。")
                case .restricted, .unavailable, .failed:
                    Text(store.state == .restricted ? String(localized: "此设备已限制 App 内购买。") :
                            store.state == .failed ? String(localized: "交易未能确认，请先查看 App Store 购买记录。") :
                            String(localized: "暂时无法获取赞助选项，请稍后再试。"))
                    Button("重新获取价格") { Task { await store.load() } }
                }
            }.meterSection()
        }
        .meterForm()
        .navigationTitle("请我喝杯咖啡")
        .task { await store.load() }
    }
}
