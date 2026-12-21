import XCTest
import StoreKitTest
import StoreKit

final class CoffeeTests: XCTestCase {
    @MainActor func testLocalTip() async throws {
        let session = try SKTestSession(configurationFileNamed: "Coffee")
        session.resetToDefaultState()
        session.disableDialogs = true
        guard session.disableDialogs else { throw XCTSkip("Local StoreKit configuration unavailable") }
        session.clearTransactions()
        defer { session.clearTransactions(); session.resetToDefaultState() }
        let store = CoffeeStore()
        await store.load()
        guard store.state == .ready else { return XCTFail("Local test product unavailable") }
        XCTAssertNotNil(store.price)
        XCTAssertTrue(session.allTransactions().isEmpty)
        await store.buy()
        XCTAssertEqual(store.state, .thanks)
        await store.buy()
        XCTAssertEqual(session.allTransactions().count, 1)
        for await result in StoreKit.Transaction.unfinished {
            XCTAssertNotEqual(result.unsafePayloadValue.productID, "lightmeter.tip.coffee")
        }
        session.askToBuyEnabled = true
        await store.load()
        await store.buy()
        XCTAssertEqual(store.state, .pending)
        await store.buy()
        XCTAssertEqual(session.allTransactions().count, 2)
        let pending = try XCTUnwrap(session.allTransactions().first { $0.state == .deferred })
        try session.approveAskToBuyTransaction(identifier: pending.identifier)
        for _ in 0..<50 where store.state == .pending {
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        XCTAssertEqual(store.state, .thanks)
    }
}
