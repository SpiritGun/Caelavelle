import Observation
import UIKit
import UserNotifications

/// The only way to the morning page: one quiet notification at eight, on mornings that have
/// something waiting. It never contains the thoughts themselves.
@MainActor
@Observable
final class MorningReminder: NSObject {
    static let shared = MorningReminder()

    private static let prefix = "morning-"
    
    /// The morning whose reminder was tapped, until the page has been closed.
    var openedDay: String?
    /// Shown once, if notifications are not allowed.
    private(set) var isNoticeShown = false

    /// Must run before launch finishes, or a tap that starts the app would be missed.
    func register() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.setNotificationCategories([
            UNNotificationCategory(identifier: "morning", actions: [], intentIdentifiers: [], options: [])
        ])
    }

    /// Asks the first time a thought is kept, then schedules. The thought is saved either way.
    /// `asking` is true while the system's question covers the screen.
    func thoughtWasKept(in saved: SavedThoughts, asking: (Bool) -> Void) async {
        let center = UNUserNotificationCenter.current()
        var status = await center.notificationSettings().authorizationStatus
        if status == .notDetermined {
            asking(true)
            let isAllowed = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
            asking(false)
            status = isAllowed ? .authorized : .denied
        }
        if status == .denied { showNoticeOnce() }
        await sync(with: saved)
    }

    /// Keeps exactly one reminder, for the next morning, while anything is waiting.
    func sync(with saved: SavedThoughts) async {
        let center = UNUserNotificationCenter.current()
        let next = Morning.next(after: Date()), day = Morning.day(of: next), id = Self.prefix + day
        let isNeeded = !saved.items.isEmpty
        let pending = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(Self.prefix) }
        center.removePendingNotificationRequests(withIdentifiers: pending.filter { !isNeeded || $0 != id })
        if !isNeeded {
            let shown = await center.deliveredNotifications().map(\.request.identifier).filter { $0.hasPrefix(Self.prefix) }
            center.removeDeliveredNotifications(withIdentifiers: shown)
            return
        }
        guard !pending.contains(id) else { return }
        let content = UNMutableNotificationContent()
        content.title = "Good morning"
        content.body = "You left a few things for today."
        content.categoryIdentifier = "morning"
        content.sound = .default
        content.userInfo = ["day": day]
        // Without a time zone, eight o'clock follows the phone when it travels.
        let when = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: next)
        let trigger = UNCalendarNotificationTrigger(dateMatching: when, repeats: false)
        try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }

    private func showNoticeOnce() {
        let key = "morningNoticeShown"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
        isNoticeShown = true
        Task {
            try? await Task.sleep(for: .seconds(7))
            isNoticeShown = false
        }
    }
}

extension MorningReminder: UNUserNotificationCenterDelegate {
    /// With the app open the banner still appears, but nothing on screen changes.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void) {
        done([.banner, .list, .sound])
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler done: @escaping () -> Void) {
        let content = response.notification.request.content
        if response.actionIdentifier == UNNotificationDefaultActionIdentifier, content.categoryIdentifier == "morning",
           let day = content.userInfo["day"] as? String {
            DispatchQueue.main.async { MorningReminder.shared.openedDay = day }
        }
        done()
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        MorningReminder.shared.register()
        return true
    }
}
