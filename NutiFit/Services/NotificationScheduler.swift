import Foundation
import UserNotifications

/// Schedules local notifications for the ACTIVE profile only.
///
/// Requests are built by `NotificationPlanner` (NutiFitCore) with identifiers that
/// contain the profile id. On every refresh all NutiFit requests are removed and the
/// active profile's are added, so switching profile never leaves the other
/// profile's reminders behind. Nothing is scheduled without permission.
@MainActor
final class NotificationScheduler {
    private let center = UNUserNotificationCenter.current()

    func authorizationStatus() async -> UNAuthorizationStatus {
        await center.notificationSettings().authorizationStatus
    }

    /// Asks for permission the first time a reminder is enabled. Returns whether allowed.
    func requestAuthorizationIfNeeded() async -> Bool {
        switch await authorizationStatus() {
        case .authorized, .provisional, .ephemeral:
            return true
        case .notDetermined:
            return (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        case .denied:
            return false
        @unknown default:
            return false
        }
    }

    func refresh(for profile: Profile?, todaySummary: Macros?, now: Date = Date(), calendar: Calendar = .current) async {
        let pending = await center.pendingNotificationRequests()
        let ours = pending.map(\.identifier).filter { $0.hasPrefix("nutifit.") }
        center.removePendingNotificationRequests(withIdentifiers: ours)

        guard let profile else { return }
        let settings = profile.notificationSettings
        guard settings.anyEnabled else { return }
        let status = await authorizationStatus()
        guard status == .authorized || status == .provisional || status == .ephemeral else { return }

        let plan = NotificationPlanner.plan(
            profileID: profile.id,
            settings: settings,
            todaySummary: todaySummary,
            targets: profile.targetMacros,
            now: now,
            calendar: calendar
        )
        for planned in plan {
            let content = UNMutableNotificationContent()
            content.title = planned.title
            content.body = planned.body
            content.sound = .default
            content.threadIdentifier = "nutifit.\(profile.id.uuidString)"
            let trigger: UNCalendarNotificationTrigger
            switch planned.trigger {
            case .daily(let hour, let minute):
                trigger = UNCalendarNotificationTrigger(dateMatching: DateComponents(hour: hour, minute: minute), repeats: true)
            case .once(let components):
                trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            }
            try? await center.add(UNNotificationRequest(identifier: planned.identifier, content: content, trigger: trigger))
        }
    }
}
