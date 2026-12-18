import UIKit

/// Light touches only. Turn them off in the menu.
@MainActor
enum Haptics {
    static var enabled: Bool {
        get { UserDefaults.standard.object(forKey: "dd.haptics") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "dd.haptics") }
    }

    static func holed() {
        guard enabled else { return }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    static func celebrate(big: Bool) {
        guard enabled else { return }
        let g = UIImpactFeedbackGenerator(style: big ? .heavy : .medium)
        g.impactOccurred()
        if big {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { g.impactOccurred(intensity: 0.7) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.24) { g.impactOccurred(intensity: 0.5) }
        }
    }

    static func tick() {
        guard enabled else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    /// A faint notch as the pull passes each quarter of full power, a firmer one at full.
    static func powerNotch(full: Bool) {
        guard enabled else { return }
        UIImpactFeedbackGenerator(style: full ? .medium : .light).impactOccurred(intensity: full ? 0.8 : 0.3)
    }

    static func strike(power: Double, putt: Bool) {
        guard enabled else { return }
        UIImpactFeedbackGenerator(style: putt ? .soft : .rigid).impactOccurred(intensity: putt ? 0.45 : 0.45 + 0.5 * power)
    }

    /// A swipe put spin on the ball: a quick double tap, firmer when it was early (full spin).
    static func spin(full: Bool) {
        guard enabled else { return }
        let g = UIImpactFeedbackGenerator(style: .light)
        g.impactOccurred(intensity: full ? 0.9 : 0.55)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.07) { g.impactOccurred(intensity: full ? 0.7 : 0.4) }
    }

    static func land() {
        guard enabled else { return }
        UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.4)
    }

    static func penalty() {
        guard enabled else { return }
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
    }
}
