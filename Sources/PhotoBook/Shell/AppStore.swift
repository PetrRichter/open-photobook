import Foundation

// Outside, so that `test.sh` finds it for `Languages`.
struct ExtrasMissing: LocalizedError { var errorDescription: String? { String(localized: "The extras cannot be bought right now.") } }

#if STORE
import AppKit
import StoreKit

/// Apple takes the payment and remembers it; the app itself makes no connection and keeps no note of its own.
/// Only in the App Store version (`make-app.sh store`).
@MainActor final class AppStoreCashier: Cashier {
    /// The same as in App Store Connect: a non-consumable purchase.
    static let extras = "com.open-photobook.app.extras"
    private var product: Product?

    private func found() async throws -> Product {
        if let product { return product }
        guard let new = try await Product.products(for: [Self.extras]).first else { throw ExtrasMissing() }
        product = new
        return new
    }
    func price() async throws -> String { try await found().displayPrice }

    func buy() async throws -> Purchase {
        let product = try await found()
        guard let window = NSApp.mainWindow ?? NSApp.windows.first(where: \.isVisible) else { throw ExtrasMissing() }
        switch try await product.purchase(confirmIn: window) {
        case .success(let result):
            let paid = try result.payloadValue  // throws if Apple's signature is wrong
            await paid.finish()
            return .bought
        case .pending: return .waiting
        case .userCancelled: return .cancelled
        @unknown default: return .cancelled
        }
    }
    func restore() async throws {
        do { try await StoreKit.AppStore.sync() } catch StoreKitError.userCancelled { throw CancellationError() }
    }
    func owns() async -> Bool {
        for await result in Transaction.currentEntitlements {
            if case .verified(let paid) = result, paid.productID == Self.extras, paid.revocationDate == nil { return true }
        }
        return false
    }
    func watch(_ changed: @escaping @MainActor () async -> Void) {
        Task {
            for await result in Transaction.updates {
                if case .verified(let paid) = result { await paid.finish() }
                await changed()
            }
        }
    }
}
#endif
