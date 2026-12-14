import UIKit

enum Haptics {
    @MainActor static func holed() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    @MainActor static func tick() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }
}
