import SwiftUI
import StoreKit
import DivotCore

/// The All Worlds offer: what it opens, what stays free, one Buy button and Restore Purchases.
/// `onUnlocked` runs after a purchase or restore opens the worlds (to start the world that was tapped).
struct AllWorldsView: View {
    var onUnlocked: () -> Void = {}
    @Environment(\.dismiss) private var dismiss
    @State private var redeeming = false
    private var store: Store { Store.shared }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("All Worlds").font(.system(size: 34, weight: .black, design: .rounded))
                    Text("Every practice world and every real Utah course, yours for good. Pay once, no subscription.")
                        .font(.system(size: 16, weight: .semibold, design: .rounded)).foregroundStyle(Ink.muted)

                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                        ForEach(Themes.all.filter { !Store.freeWorlds.contains($0.id) }, id: \.id) { th in
                            tile(th, name: th.name)
                        }
                        ForEach(RealCourses.all) { rc in tile(rc.themeValue, name: rc.name) }
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        line("checkmark.circle.fill", "Today's course, Pinecrest Links and challenges stay free.")
                        line("scalemass.fill", "Nothing you buy changes how the ball flies. The leaderboard stays fair.")
                        line("arrow.triangle.2.circlepath", "Works on every iPhone signed in to your Apple Account.")
                    }
                    .padding(14)
                    .clay()

                    if let p = store.problem {
                        Text(p).font(.system(size: 14, weight: .semibold, design: .rounded)).foregroundStyle(Ink.muted)
                    }
                }
                .foregroundStyle(Ink.ink)
                .padding(16).padding(.bottom, 24)
            }
            .background(Ink.cream.ignoresSafeArea())
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 6) {
                    if store.ownsAllWorlds {
                        bigButton("Unlocked. Let's play") { dismiss(); onUnlocked() }
                    } else {
                        bigButton(store.busy ? "One moment…" : "Unlock all worlds · \(store.price)") {
                            Task { if await store.buy() { dismiss(); onUnlocked() } }
                        }
                        Button("Restore Purchases") {
                            Task {
                                await store.restore()
                                if store.ownsAllWorlds { dismiss(); onUnlocked() }
                            }
                        }
                        .font(.system(size: 16, weight: .heavy, design: .rounded)).foregroundStyle(Ink.ink)
                        .frame(minHeight: 44)
                        .disabled(store.busy)
                        Button("Have a code? Redeem it") { redeeming = true }
                            .font(.system(size: 15, weight: .bold, design: .rounded)).foregroundStyle(Ink.muted)
                            .frame(minHeight: 36)
                    }
                }
                .padding(.horizontal, 16).padding(.top, 8)
                .background(Ink.cream)
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { dismiss() } label: { Image(systemName: "xmark").font(.system(size: 15, weight: .black)) }
                        .foregroundStyle(Ink.ink)
                        .accessibilityLabel("Close")
                }
            }
            .task { await store.refresh() }
            .onAppear { store.problem = nil }
            .redeemCode(isPresented: $redeeming) { if store.ownsAllWorlds { dismiss(); onUnlocked() } }
        }
    }

    private func tile(_ th: Theme, name: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            CourseArt(theme: th).frame(height: 70)
                .overlay(alignment: .bottom) { Rectangle().fill(Ink.ink).frame(height: 3) }
            Text(name).font(.system(size: 14, weight: .heavy, design: .rounded))
                .lineLimit(1).minimumScaleFactor(0.7)
                .padding(.horizontal, 10).padding(.vertical, 7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .clay(radius: 16)
    }

    private func line(_ icon: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: icon).foregroundStyle(Ink.good).frame(width: 22)
            Text(text).font(.system(size: 15, weight: .semibold, design: .rounded))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func bigButton(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 20, weight: .black, design: .rounded))
                .frame(maxWidth: .infinity, minHeight: 56)
                .clay(Ink.yellow, radius: 16)
        }
        .buttonStyle(.plain)
        .disabled(store.busy)
    }
}

/// A small padlock badge for a world that needs All Worlds.
struct LockChip: View {
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "lock.fill").font(.system(size: 11, weight: .black))
            Text("All Worlds").font(.system(size: 12, weight: .heavy, design: .rounded))
        }
        .foregroundStyle(Ink.ink)
        .padding(.horizontal, 8).padding(.vertical, 4)
        .background(Ink.card, in: Capsule())
        .overlay(Capsule().stroke(Ink.ink, lineWidth: 2))
    }
}

extension View {
    /// Apple's "Redeem Code" sheet, for All Worlds offer codes given to family and friends.
    /// The unlock itself arrives as a transaction (Store listens for those); this then re-checks.
    func redeemCode(isPresented: Binding<Bool>, then: @escaping () -> Void = {}) -> some View {
        offerCodeRedemption(isPresented: isPresented) { _ in
            Task { @MainActor in
                await Store.shared.refresh()
                then()
            }
        }
    }
}
