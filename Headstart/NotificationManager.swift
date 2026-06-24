import Foundation
import UserNotifications

/// Schedules the daily-brief local notification. Best-effort: silently no-ops if permission is
/// denied so it can never block the UI.
enum NotificationManager {
    static let identifier = "headstart.dailyBrief"

    static func requestAndSchedule(hour: Int) {
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
            guard granted else { return }
            schedule(hour: hour)
        }
    }

    private static func schedule(hour: Int) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [identifier])

        let content = UNMutableNotificationContent()
        content.title = "Your week, ahead of time"
        content.body = "Open Headstart to see what's about to break this week."
        content.sound = .default

        var date = DateComponents()
        date.hour = hour
        date.minute = 0
        let trigger = UNCalendarNotificationTrigger(dateMatching: date, repeats: true)
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)
        center.add(request)
    }

    static func cancel() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [identifier])
    }
}
