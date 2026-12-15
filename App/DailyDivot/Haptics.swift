import UIKit

enum Haptics {
    @MainActor static func holed() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    @MainActor static func celebrate(big: Bool) {
        let g = UIImpactFeedbackGenerator(style: big ? .heavy : .medium)
        g.impactOccurred()
        if big {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { g.impactOccurred(intensity: 0.7) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.24) { g.impactOccurred(intensity: 0.5) }
        }
    }

    @MainActor static func tick() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }
}
