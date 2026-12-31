import Foundation

/// Deterministic statistics about wear habits over the last completed days.
/// The numbers are computed here, not by the language model, which then only phrases them.
struct WearStats {
    enum DayPeriod: CaseIterable {
        case morning, midday, evening, night

        init(hour: Int) {
            switch hour {
            case 5..<11: self = .morning
            case 11..<16: self = .midday
            case 16..<22: self = .evening
            default: self = .night
            }
        }

        var name: String {
            switch self {
            case .morning: "morning (5–11)"
            case .midday: "midday (11–16)"
            case .evening: "evening (16–22)"
            case .night: "night (22–5)"
            }
        }
    }

    static let windowDays = 28

    let days: Int
    let sessionCount: Int
    let dailyOffLimit: TimeInterval
    let averageOff: TimeInterval
    let daysOverLimit: Int
    let weekdayAverageOff: TimeInterval?
    let weekendAverageOff: TimeInterval?
    /// Weekday number (1 = Sunday) → number of days over the limit.
    let overLimitByWeekday: [Int: Int]
    let offTimeByPeriod: [DayPeriod: TimeInterval]
    let averageSessionLength: TimeInterval
    let lastWeekAverageOff: TimeInterval?
    let previousWeekAverageOff: TimeInterval?
    /// Consecutive completed days within the limit, ending yesterday.
    let currentStreak: Int

    /// Enough history for meaningful patterns.
    var hasEnoughData: Bool { days >= 3 && sessionCount >= 3 }

    init(sessions: [OffSession], dailyOffLimit: TimeInterval, now: Date = .now) {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        let windowStart = calendar.date(byAdding: .day, value: -Self.windowDays, to: today) ?? today
        let firstLogged = sessions.map(\.start).min().map { calendar.startOfDay(for: $0) } ?? today
        let start = max(windowStart, firstLogged)

        // Off-time per completed day, oldest first.
        var daily: [(day: Date, off: TimeInterval)] = []
        var day = start
        while day < today {
            daily.append((day, sessions.totalOffTime(on: day, now: now)))
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }

        let windowSessions = sessions.filter { $0.start >= start && $0.start < today && $0.end != nil }

        self.dailyOffLimit = dailyOffLimit
        days = daily.count
        sessionCount = windowSessions.count
        averageOff = Self.average(daily.map(\.off)) ?? 0
        daysOverLimit = daily.count { $0.off > dailyOffLimit }

        let isWeekend: (Date) -> Bool = { calendar.isDateInWeekend($0) }
        weekdayAverageOff = Self.average(daily.filter { !isWeekend($0.day) }.map(\.off))
        weekendAverageOff = Self.average(daily.filter { isWeekend($0.day) }.map(\.off))

        var overByWeekday: [Int: Int] = [:]
        for entry in daily where entry.off > dailyOffLimit {
            overByWeekday[calendar.component(.weekday, from: entry.day), default: 0] += 1
        }
        overLimitByWeekday = overByWeekday

        // Attribute each session to the part of the day it started in.
        var byPeriod: [DayPeriod: TimeInterval] = [:]
        var totalLength: TimeInterval = 0
        for session in windowSessions {
            let length = (session.end ?? now).timeIntervalSince(session.start)
            byPeriod[DayPeriod(hour: calendar.component(.hour, from: session.start)), default: 0] += length
            totalLength += length
        }
        offTimeByPeriod = byPeriod
        averageSessionLength = windowSessions.isEmpty ? 0 : totalLength / Double(windowSessions.count)

        let offs = daily.map(\.off)
        lastWeekAverageOff = offs.count >= 7 ? Self.average(Array(offs.suffix(7))) : nil
        previousWeekAverageOff = offs.count >= 14 ? Self.average(Array(offs.dropLast(7).suffix(7))) : nil

        currentStreak = daily.reversed().prefix { $0.off <= dailyOffLimit }.count
    }

    private static func average(_ values: [TimeInterval]) -> TimeInterval? {
        values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
    }

    // MARK: - Prompt

    /// Plain-English fact list for the model. Kept in English regardless of the UI language;
    /// the instructions tell the model which language to answer in.
    var promptFacts: String {
        var lines = [
            "Tracked days: \(days).",
            "Allowed time without aligners: \(Self.duration(dailyOffLimit)) per day.",
            "Average time without aligners: \(Self.duration(averageOff)) per day.",
            "Days over the limit: \(daysOverLimit) of \(days).",
        ]
        if let weekdayAverageOff, let weekendAverageOff {
            lines.append("Average on weekdays: \(Self.duration(weekdayAverageOff)); on weekends: \(Self.duration(weekendAverageOff)).")
        }
        if let (weekday, count) = overLimitByWeekday.max(by: { $0.value < $1.value }), count >= 2 {
            lines.append("Over the limit most often on \(Self.weekdayName(weekday)) (\(count) times).")
        }
        let totalByPeriod = offTimeByPeriod.values.reduce(0, +)
        if totalByPeriod > 0 {
            let shares = DayPeriod.allCases.map { period in
                "\(period.name) \(Int(((offTimeByPeriod[period] ?? 0) / totalByPeriod * 100).rounded()))%"
            }
            lines.append("Share of time without aligners by time of day: \(shares.joined(separator: ", ")).")
        }
        lines.append("Removals per day: \(String(format: "%.1f", Double(sessionCount) / Double(max(days, 1)))); a removal lasts \(Self.duration(averageSessionLength)) on average.")
        if let lastWeekAverageOff, let previousWeekAverageOff {
            lines.append("Average time without aligners in the last 7 days: \(Self.duration(lastWeekAverageOff)); in the 7 days before: \(Self.duration(previousWeekAverageOff)).")
        }
        lines.append("Current streak of days within the limit: \(currentStreak).")
        return lines.map { "- \($0)" }.joined(separator: "\n")
    }

    private static func duration(_ seconds: TimeInterval) -> String {
        let minutes = Int((seconds / 60).rounded())
        return minutes >= 60 ? "\(minutes / 60)h \(minutes % 60)m" : "\(minutes)m"
    }

    private static func weekdayName(_ weekday: Int) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "en_US")
        return calendar.weekdaySymbols[(weekday - 1 + 7) % 7]
    }
}
