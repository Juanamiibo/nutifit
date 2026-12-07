import Foundation
import UserNotifications
import NutriFitCore

/// Schedules the profile's reminders as local notifications on this iPhone.
enum NotificationScheduler {
    /// Replaces every pending NutriFit reminder with the ones the settings ask for.
    /// Asks for permission only when a reminder is turned on. Returns false when
    /// reminders are wanted but notifications are not allowed.
    static func apply(_ settings: NotificationSettings) async -> Bool {
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        let plan = ReminderPlanner.plan(settings)
        guard !plan.isEmpty else { return true }
        let granted = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
        guard granted else { return false }
        for reminder in plan {
            let content = UNMutableNotificationContent()
            content.title = reminder.title
            content.body = reminder.body
            content.sound = .default
            let trigger = UNCalendarNotificationTrigger(
                dateMatching: DateComponents(hour: reminder.time.hour, minute: reminder.time.minute),
                repeats: true
            )
            try? await center.add(UNNotificationRequest(identifier: reminder.id, content: content, trigger: trigger))
        }
        return true
    }
}
