import SwiftUI

@main
struct DailyDivotApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @Environment(\.scenePhase) private var scenePhase
    // Owned here, not in RootView: the App is made once, but RootView is re-created whenever this
    // body runs again (scenePhase and the player both trigger that), and each copy would build its own.
    @State private var game = Game()
    @State private var rig = SceneRig()

    var body: some Scene {
        WindowGroup {
            RootView(game: game, rig: rig)
                .statusBarHidden()
                .persistentSystemOverlays(.hidden)
                // Text follows the reader's size (see ScaledFont), up to the first accessibility size:
                // past that the cards and pills, laid out for a phone held in one hand, stop fitting.
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                .onOpenURL { Leaderboard.shared.handle(url: $0) }
                .task { Reminders.shared.schedule() }
                .onChange(of: scenePhase, initial: true) { _, p in if p == .active { Push.shared.sync() } }
                .onChange(of: Leaderboard.shared.player) { _, _ in Push.shared.sync() }
        }
    }
}

/// Colours shared by the HUD and cards (same palette as the web game).
enum Ink {
    static let ink = Color(hex: "#2b2541")
    static let card = Color(hex: "#fffaf0")
    static let yellow = Color(hex: "#ffd23f")
    static let muted = Color(hex: "#6d5f86")
}

extension Color {
    init(hex: String) { self.init(uiColor: UIColor(hex: hex)) }
}

extension UIColor {
    convenience init(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s.removeFirst() }
        var v: UInt64 = 0
        Scanner(string: s).scanHexInt64(&v)
        self.init(red: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255,
                  blue: CGFloat(v & 0xFF) / 255, alpha: 1)
    }

    /// Blend toward another colour by a fraction (0 = self, 1 = other).
    func mixed(with other: UIColor, _ f: CGFloat) -> UIColor {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        var r2: CGFloat = 0, g2: CGFloat = 0, b2: CGFloat = 0, a2: CGFloat = 0
        getRed(&r, green: &g, blue: &b, alpha: &a)
        other.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        return UIColor(red: r + (r2 - r) * f, green: g + (g2 - g) * f, blue: b + (b2 - b) * f, alpha: a + (a2 - a) * f)
    }

    /// Darken by a fraction (0...1), like the web game's colour noise.
    func darker(_ f: CGFloat) -> UIColor {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        getRed(&r, green: &g, blue: &b, alpha: &a)
        return UIColor(red: r * (1 - f), green: g * (1 - f), blue: b * (1 - f), alpha: a)
    }
}
