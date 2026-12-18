import UIKit
import UserNotifications

/// Challenge alerts sent by the server: a friend challenged you, how it ended, and time running out.
/// The phone gets a token from Apple and hands it to the leaderboard server, which does the sending.
@MainActor @Observable
final class Push {
    static let shared = Push()

    var enabled: Bool = UserDefaults.standard.object(forKey: "dd.push") as? Bool ?? true {
        didSet { UserDefaults.standard.set(enabled, forKey: "dd.push"); enabled ? ask() : sync() }
    }
    private(set) var denied = false
    /// Set when a challenge alert is tapped; the menu then opens the Challenges page.
    var openChallenges = false
    /// Counts those taps, so any sheet in the way can close itself.
    private(set) var taps = 0

    func tapped() {
        taps += 1
        openChallenges = true
        Task { await Challenges.shared.refresh() }
    }

    /// The token the server has for this phone, until the server confirms it's gone.
    @ObservationIgnored private var registered: String? = UserDefaults.standard.string(forKey: "dd.push.token") {
        didSet { UserDefaults.standard.set(registered, forKey: "dd.push.token") }
    }
    /// What was last sent this launch, so coming back to the app doesn't post the same thing again.
    @ObservationIgnored private var posted = ""

    /// Shows the system's question if it was never answered. Called when a challenge is sent or waiting.
    func ask() {
        guard enabled, Leaderboard.shared.player != nil else { return }
        Task {
            _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
            Reminders.shared.schedule()
            sync()
        }
    }

    /// Brings the server in line with the switch and the phone's permission. Never shows a question.
    func sync() {
        Task {
            let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
            denied = status == .denied
            guard Leaderboard.shared.player != nil else { return }
            if enabled, status == .authorized || status == .provisional {
                UIApplication.shared.registerForRemoteNotifications()   // answers in got(_:)
            } else if !enabled, let t = registered {
                let r: Reply? = await Leaderboard.shared.call("DELETE", "v1/devices/\(t)")
                if r != nil, !enabled { registered = nil; posted = "" }
            }
        }
    }

    private struct Reply: Decodable { var ok: Bool }

    func got(_ data: Data) {
        guard enabled, let player = Leaderboard.shared.player else { return }
        let token = data.map { String(format: "%02x", $0) }.joined()
        let tz = TimeZone.current.secondsFromGMT() / 60
        let key = "\(token) \(player.id) \(tz)"
        guard key != posted else { return }
        // Builds run from Xcode use Apple's test service; TestFlight and the App Store use the real one.
        #if DEBUG
        let sandbox = true
        #else
        let sandbox = false
        #endif
        Task {
            let r: Reply? = await Leaderboard.shared.call("POST", "v1/devices", body: ["token": token, "sandbox": sandbox, "tz": tz])
            guard r != nil else { return }
            registered = token
            posted = key
            if !enabled { sync() }   // switched off while this was on its way
        }
    }
}

/// UIKit's side of push: receives the token and taps on notifications.
final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ app: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func application(_ app: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken token: Data) { Push.shared.got(token) }

    func application(_ app: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        print("Push: couldn't register: \(error.localizedDescription)")
    }

    /// Dimple is open: still show the banner, and bring the challenge list up to date.
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent n: UNNotification) async -> UNNotificationPresentationOptions {
        if n.request.content.userInfo["challenge"] != nil { Task { @MainActor in await Challenges.shared.refresh() } }
        return [.banner, .list, .sound]
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive r: UNNotificationResponse) async {
        guard r.notification.request.content.userInfo["challenge"] != nil else { return }
        await MainActor.run { Push.shared.tapped() }
    }
}
