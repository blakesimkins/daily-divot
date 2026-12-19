import Foundation
import DivotCore
import UserNotifications
import DivotCore

/// A daily "today's course is ready" reminder, scheduled on the phone (no server needed).
@MainActor @Observable
final class Reminders {
    static let shared = Reminders()

    var enabled: Bool = UserDefaults.standard.object(forKey: "dd.remind") as? Bool ?? true {
        didSet { UserDefaults.standard.set(enabled, forKey: "dd.remind"); enabled ? turnOn() : schedule() }
    }
    /// Minutes after midnight, in the phone's own time zone (default 5:30 PM, Blake 2026-12-18).
    var minuteOfDay: Int = UserDefaults.standard.object(forKey: "dd.remindAt") as? Int ?? 17 * 60 + 30 {
        didSet { UserDefaults.standard.set(minuteOfDay, forKey: "dd.remindAt"); schedule() }
    }
    private(set) var denied = false

    var time: Date {
        get { Calendar.current.date(bySettingHour: minuteOfDay / 60, minute: minuteOfDay % 60, second: 0, of: Date()) ?? Date() }
        set { let c = Calendar.current.dateComponents([.hour, .minute], from: newValue); minuteOfDay = (c.hour ?? 17) * 60 + (c.minute ?? 0) }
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

    /// How many days ahead reminders are set. The app refreshes them each time it opens and after
    /// each daily round, so a player who keeps playing always has a week queued.
    private static let daysAhead = 7
    private static let ids = ["daily"] + (0..<daysAhead).map { "daily-\($0)" }

    /// The latest scheduling run. Runs go one at a time, so turning reminders off can't be undone
    /// by an older run that was still adding them.
    @ObservationIgnored private var scheduling: Task<Void, Never>?

    /// Set one reminder per day for the next week at the chosen time (phone's time zone),
    /// skipping today if today's course is already played.
    func schedule() {
        let previous = scheduling
        previous?.cancel()
        scheduling = Task {
            await previous?.value   // let a cancelled run finish what it's adding before clearing
            let center = UNUserNotificationCenter.current()
            center.removePendingNotificationRequests(withIdentifiers: Self.ids)   // "daily" = the old repeating one
            let settings = await center.notificationSettings()
            // Also catches a change made in the Settings app while Dimple was away.
            denied = settings.authorizationStatus == .denied
            // Read after the await: the switch or the time may have changed meanwhile.
            guard !Task.isCancelled, enabled,
                  settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else { return }
            let minute = minuteOfDay
            let skipToday = Game.dailyCards(CourseDate.today()).count >= 9
            let cal = Calendar.current
            let now = Date()
            for i in 0..<Self.daysAhead {
                guard !Task.isCancelled else { return }
                guard let day = cal.date(byAdding: .day, value: i, to: now),
                      let at = cal.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: day),
                      at > now else { continue }
                if i == 0 && skipToday { continue }
                let content = UNMutableNotificationContent()
                content.title = "Today's course is ready"
                content.body = "Nine new holes are waiting. Can you beat par?"
                content.sound = .default
                let when = cal.dateComponents([.year, .month, .day, .hour, .minute], from: at)
                let req = UNNotificationRequest(identifier: "daily-\(i)", content: content,
                                                trigger: UNCalendarNotificationTrigger(dateMatching: when, repeats: false))
                try? await center.add(req)
            }
        }
    }
}
