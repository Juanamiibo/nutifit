import Foundation

/// The current time. UI tests can pin the hour of day with the environment
/// variable NUTRIFIT_NOW_HOUR (for example "20"), so time-based proposals are
/// predictable; otherwise it is simply the real time.
enum AppClock {
    static func now() -> Date {
        let environment = ProcessInfo.processInfo.environment
        guard ProcessInfo.processInfo.arguments.contains(AppLaunch.uiTestingArgument),
              let text = environment["NUTRIFIT_NOW_HOUR"], let hour = Int(text) else {
            return Date()
        }
        return Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: Date()) ?? Date()
    }
}
