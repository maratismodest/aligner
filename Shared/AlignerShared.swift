import Foundation

// Code compiled into both the app and the widget extension.
// `nonisolated` because the app target defaults to MainActor isolation, while widgets
// and intents use these types off the main actor.

/// App Group shared by the app and the widget extension.
nonisolated let appGroupID = "group.com.maratismodest.smiletrack"

/// User settings stored in the App Group so widgets see them too.
nonisolated enum AlignerSettings {
    static let dailyOffLimitKey = "dailyOffLimit"
    static let defaultDailyOffLimit: TimeInterval = 2 * 60 * 60
    static var defaults: UserDefaults? { UserDefaults(suiteName: appGroupID) }

    /// Maximum time per day the aligners may be out, as prescribed by the orthodontist.
    static var dailyOffLimit: TimeInterval {
        let stored = defaults?.double(forKey: dailyOffLimitKey) ?? 0
        return stored > 0 ? stored : defaultDailyOffLimit
    }
}

/// Maximum time per day the aligners may be out of the mouth.
nonisolated var dailyOffLimit: TimeInterval { AlignerSettings.dailyOffLimit }

nonisolated extension TimeInterval {
    /// "1:05:03"-style representation.
    var clockString: String {
        Duration.seconds(Int(self)).formatted(.time(pattern: .hourMinuteSecond))
    }

    /// "2h 30m"-style representation for durations like the daily limit.
    var hoursMinutesString: String {
        Duration.seconds(Int(self)).formatted(.units(allowed: [.hours, .minutes], width: .narrow))
    }

    /// "1:05"-style representation for compact widgets.
    var hourMinuteString: String {
        Duration.seconds(Int(self)).formatted(.time(pattern: .hourMinute))
    }
}

/// Tray schedule math shared by the app's `TreatmentPlan` and the widgets.
nonisolated struct TraySchedule: Codable, Hashable {
    /// Day the first tray is put on.
    var startDate: Date
    var totalTrays: Int
    var daysPerTray: Int

    /// First day of wearing tray number `tray` (1-based).
    func firstDay(ofTray tray: Int) -> Date {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: startDate)
        return calendar.date(byAdding: .day, value: (tray - 1) * daysPerTray, to: start) ?? start
    }

    /// Tray worn on `date`: 0 before treatment starts, `totalTrays + 1` after it ends.
    func currentTray(on date: Date) -> Int {
        let calendar = Calendar.current
        let days = calendar.dateComponents(
            [.day],
            from: calendar.startOfDay(for: startDate),
            to: calendar.startOfDay(for: date)
        ).day ?? 0
        guard days >= 0 else { return 0 }
        return Swift.min(days / daysPerTray + 1, totalTrays + 1)
    }
}

/// Minimal state the app publishes for widgets and controls, which can't read the SwiftData store.
nonisolated struct AlignerSnapshot: Codable, Hashable {
    /// When the aligners were taken out; `nil` while they're in.
    var offSince: Date?
    /// Start of the day `completedOffTime` was counted for.
    var day: Date
    /// Off-time of finished sessions on `day`.
    var completedOffTime: TimeInterval
    var schedule: TraySchedule?

    static let empty = AlignerSnapshot(offSince: nil, day: .distantPast, completedOffTime: 0, schedule: nil)

    var isOut: Bool { offSince != nil }

    /// Total off-time on the calendar day of `date`, including the ongoing session.
    func usedOffTime(at date: Date) -> TimeInterval {
        let calendar = Calendar.current
        var used = calendar.isDate(day, inSameDayAs: date) ? completedOffTime : 0
        if let offSince {
            // A session crossing midnight only counts from the start of the new day.
            let from = max(offSince, calendar.startOfDay(for: date))
            used += max(0, date.timeIntervalSince(from))
        }
        return used
    }

    /// Moment today's limit runs out if the aligners stay out (meaningful only while out).
    func limitReachedAt(from date: Date) -> Date {
        date.addingTimeInterval(dailyOffLimit - usedOffTime(at: date))
    }

    // MARK: - Storage

    private static let key = "alignerSnapshot"
    private static var defaults: UserDefaults? { AlignerSettings.defaults }

    static func load() -> AlignerSnapshot {
        guard let data = defaults?.data(forKey: key),
              let snapshot = try? JSONDecoder().decode(AlignerSnapshot.self, from: data)
        else { return .empty }
        return snapshot
    }

    func save() {
        guard let data = try? JSONEncoder().encode(self) else { return }
        Self.defaults?.set(data, forKey: Self.key)
    }
}
