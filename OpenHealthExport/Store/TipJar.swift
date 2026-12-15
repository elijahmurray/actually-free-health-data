import StoreKit
import SwiftUI

/// Consumable tips via StoreKit 2. No receipts are sent anywhere; Apple handles the purchase.
@MainActor
final class TipJar: ObservableObject {
    struct Tier: Identifiable, Equatable {
        var id: String
        var title: String
        var symbol: String
        var fallbackPrice: String
    }

    static let tiers: [Tier] = [
        Tier(id: "com.elijahmurray.openhealthexport.tip.small", title: "Small tip", symbol: "cup.and.saucer.fill", fallbackPrice: "$0.99"),
        Tier(id: "com.elijahmurray.openhealthexport.tip.medium", title: "Medium tip", symbol: "takeoutbag.and.cup.and.straw.fill", fallbackPrice: "$2.99"),
        Tier(id: "com.elijahmurray.openhealthexport.tip.large", title: "Large tip", symbol: "party.popper.fill", fallbackPrice: "$4.99"),
    ]

    enum State: Equatable { case idle, loading, purchasing(String), thanks, failed(String) }

    @Published var products: [String: Product] = [:]
    @Published var state: State = .idle
    @Published var loaded = false
    private var updates: Task<Void, Never>?

    init() {
        guard !Launch.isRunningTests else { return }
        updates = Task {
            for await result in Transaction.updates {
                if case let .verified(t) = result { await t.finish() }
            }
        }
    }

    deinit { updates?.cancel() }

    func load() async {
        guard products.isEmpty else { return }
        do {
            let list = try await Product.products(for: Self.tiers.map(\.id))
            products = Dictionary(uniqueKeysWithValues: list.map { ($0.id, $0) })
        } catch {
            products = [:]
        }
        loaded = true
    }

    func price(_ tier: Tier) -> String { products[tier.id]?.displayPrice ?? tier.fallbackPrice }
    func available(_ tier: Tier) -> Bool { products[tier.id] != nil }

    func buy(_ tier: Tier) async {
        guard let product = products[tier.id] else {
            state = .failed("Tips aren't available right now. Try again later.")
            return
        }
        state = .purchasing(tier.id)
        do {
            switch try await product.purchase() {
            case let .success(.verified(transaction)):
                await transaction.finish()
                state = .thanks
            case .success(.unverified):
                state = .failed("Apple couldn't verify that purchase.")
            case .userCancelled, .pending:
                state = .idle
            @unknown default:
                state = .idle
            }
        } catch {
            state = .failed(error.localizedDescription)
        }
    }
}
