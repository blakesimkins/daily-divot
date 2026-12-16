import Foundation
import UserNotifications

/// A daily "today's course is ready" reminder, scheduled on the phone (no server needed).
@MainActor @Observable
final class Reminders {
    static let shared = Reminders()

    var enabled: Bool = UserDefaults.standard.object(forKey: "dd.remind") as? Bool ?? true {
        didSet { UserDefaults.standard.set(enabled, forKey: "dd.remind"); enabled ? turnOn() : schedule() }
    }
    /// Minutes after midnight (default 9:00 AM).
    var minuteOfDay: Int = UserDefaults.standard.object(forKey: "dd.remindAt") as? Int ?? 9 * 60 {
        didSet { UserDefaults.standard.set(minuteOfDay, forKey: "dd.remindAt"); schedule() }
    }
    private(set) var denied = false

    var time: Date {
        get { Calendar.current.date(bySettingHour: minuteOfDay / 60, minute: minuteOfDay % 60, second: 0, of: Date()) ?? Date() }
        set { let c = Calendar.current.dateComponents([.hour, .minute], from: newValue); minuteOfDay = (c.hour ?? 9) * 60 + (c.minute ?? 0) }
    }

    /// Asked once, after the player's first finished round.
    func askAfterFirstRound() {
        guard !UserDefaults.standard.bool(forKey: "dd.remindAsked") else { return }
        UserDefaults.standard.set(true, forKey: "dd.remindAsked")
        if enabled { turnOn() }
    }

    private func turnOn() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { ok, _ in
            Task { @MainActor in
                self.denied = !ok
                self.schedule()
                Push.shared.sync()
            }
        }
    }

    /// Replace any pending reminder with one at the chosen time, every day.
    func schedule() {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ["daily"])
        guard enabled else { return }
        center.getNotificationSettings { s in
            guard s.authorizationStatus == .authorized || s.authorizationStatus == .provisional else { return }
            let content = UNMutableNotificationContent()
            content.title = "Today's course is ready"
            content.body = "Nine new holes are waiting. Can you beat par?"
            content.sound = .default
            var when = DateComponents()
            Task { @MainActor in
                when.hour = self.minuteOfDay / 60
                when.minute = self.minuteOfDay % 60
                let req = UNNotificationRequest(identifier: "daily", content: content,
                                                trigger: UNCalendarNotificationTrigger(dateMatching: when, repeats: true))
                try? await center.add(req)
            }
        }
    }
}
