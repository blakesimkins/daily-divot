import Foundation
import Observation
import StoreKit
import DivotCore

/// The one thing Dimple sells: "All Worlds", a one-time unlock for every practice world
/// and real course. Today's course, Pinecrest Links and challenges stay free for everyone,
/// and nothing bought changes how the ball flies (the leaderboard replays shots with
/// normal physics), so the purchase is places to play, not an edge.
@MainActor @Observable
final class Store {
    static let shared = Store()

    /// Must match the In-App Purchase created in App Store Connect (type: Non-Consumable).
    static let allWorldsID = "com.blakesimkins.dailydivot.allworlds"

    /// Whether the worlds are for sale at all. Off for now (Blake, 2026-12-18: not ready to make
    /// courses paid): every world is free, and the padlocks, offer and Purchases rows are hidden.
    /// Turn on to sell All Worlds again; nothing else needs changing.
    static let selling = false

    /// Worlds everyone can play without buying anything.
    static let freeWorlds: Set<String> = ["daily", "challenge", "links"]

    /// The App Store's listing for All Worlds (price in the player's currency), once loaded.
    private(set) var product: Product?
    /// True once All Worlds is bought (or restored). Remembered so the app opens unlocked
    /// offline; the App Store's answer replaces it on every launch.
    private(set) var ownsAllWorlds = UserDefaults.standard.bool(forKey: "dd.allWorlds") {
        didSet { UserDefaults.standard.set(ownsAllWorlds, forKey: "dd.allWorlds") }
    }
    private(set) var busy = false
    /// A plain-language note after a purchase or restore that didn't go through.
    var problem: String?

    @ObservationIgnored private var updates: Task<Void, Never>?

    private init() {
        #if DEBUG
        // Test builds: `-allWorlds` opens every world without buying (screenshots, autoplay).
        if ProcessInfo.processInfo.arguments.contains("-allWorlds") { ownsAllWorlds = true }
        #endif
        // Purchases finished outside the app (Ask to Buy approved, bought on another phone, refunds).
        updates = Task { [weak self] in
            for await result in Transaction.updates {
                if case .verified(let t) = result { await t.finish() }
                await self?.refresh()
            }
        }
    }

    /// The price to show on the button, such as "$3.99".
    var price: String { product?.displayPrice ?? "$3.99" }

    func canPlay(_ world: String) -> Bool {
        !Store.selling || ownsAllWorlds || Store.freeWorlds.contains(RealCourses.baseID(world)) || ProcessInfo.processInfo.arguments.contains("-autoplay")
    }

    /// Loads the price and checks what this Apple Account owns. Called at launch and on return to the app.
    func refresh() async {
        if product == nil {
            product = try? await Product.products(for: [Store.allWorldsID]).first
        }
        var owns = false
        for await result in Transaction.currentEntitlements {
            if case .verified(let t) = result, t.productID == Store.allWorldsID, t.revocationDate == nil { owns = true }
        }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-allWorlds") { owns = true }
        #endif
        ownsAllWorlds = owns
    }

    /// Shows Apple's payment sheet. Returns true if All Worlds is now unlocked.
    @discardableResult
    func buy() async -> Bool {
        guard !busy else { return false }
        busy = true
        problem = nil
        defer { busy = false }
        if product == nil { await refresh() }
        guard let product else {
            problem = "Couldn't reach the App Store. Check your connection and try again."
            return false
        }
        do {
            switch try await product.purchase() {
            case .success(let result):
                guard case .verified(let t) = result else {
                    problem = "The App Store couldn't confirm that purchase. Try Restore Purchases."
                    return false
                }
                await t.finish()
                ownsAllWorlds = true
                return true
            case .pending:
                problem = "Waiting for approval. Worlds open as soon as it's approved."
                return false
            case .userCancelled:
                return false
            @unknown default:
                return false
            }
        } catch {
            problem = "The purchase didn't go through. Nothing was charged."
            return false
        }
    }

    /// Restore Purchases: asks the App Store for everything this Apple Account has bought.
    func restore() async {
        guard !busy else { return }
        busy = true
        problem = nil
        defer { busy = false }
        do { try await AppStore.sync() } catch {
            // Cancelling the Apple Account sign-in lands here too; still check what we already know.
        }
        await refresh()
        if !ownsAllWorlds { problem = "No All Worlds purchase found for this Apple Account." }
    }
}
