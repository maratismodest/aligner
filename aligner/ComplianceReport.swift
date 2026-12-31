import Foundation

/// Wear-time statistics for the orthodontist, grouped by tray (or by week without a plan).
/// Only completed days are counted — today is still in progress.
struct ComplianceReport {
    struct Row: Identifiable {
        let id: Int
        /// Tray number, or week number when there's no plan.
        let number: Int
        let firstDay: Date
        let lastDay: Date
        let days: Int
        let averageWear: TimeInterval
        let daysOnTarget: Int
        let maxOffTime: TimeInterval
    }

    let generatedAt: Date
    let periodStart: Date
    let periodEnd: Date
    let dailyOffLimit: TimeInterval
    let totalDays: Int
    let averageWear: TimeInterval
    let daysOnTarget: Int
    /// `nil` without a treatment plan.
    let currentTray: Int?
    let totalTrays: Int?
    /// `true` when rows are trays, `false` when they are weeks.
    let groupedByTray: Bool
    let rows: [Row]

    var isEmpty: Bool { totalDays == 0 }
    var prescribedWear: TimeInterval { 24 * 3600 - dailyOffLimit }
    var onTargetShare: Double { totalDays == 0 ? 0 : Double(daysOnTarget) / Double(totalDays) }

    init(sessions: [OffSession], plan: TreatmentPlan?, dailyOffLimit: TimeInterval, now: Date = .now) {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        let yesterday = calendar.date(byAdding: .day, value: -1, to: today) ?? today

        // From the start of treatment (or the first logged session) through yesterday.
        let firstLogged = sessions.map(\.start).min().map { calendar.startOfDay(for: $0) }
        let start = plan.map { calendar.startOfDay(for: $0.startDate) } ?? firstLogged ?? today

        generatedAt = now
        periodStart = start
        periodEnd = yesterday
        self.dailyOffLimit = dailyOffLimit
        groupedByTray = plan != nil
        totalTrays = plan?.totalTrays
        currentTray = plan.map { min($0.currentTray(on: now), $0.totalTrays) }

        // Off-time for each completed day.
        var days: [(day: Date, off: TimeInterval)] = []
        var day = start
        while day <= yesterday {
            days.append((day, sessions.totalOffTime(on: day, now: now)))
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }

        totalDays = days.count
        daysOnTarget = days.count { $0.off <= dailyOffLimit }
        averageWear = days.isEmpty ? 0 : days.map { 24 * 3600 - $0.off }.reduce(0, +) / Double(days.count)

        // Group the days into trays or weeks.
        let groupIndex: (Date) -> Int = { day in
            if let plan { return plan.currentTray(on: day) }
            let offset = calendar.dateComponents([.day], from: start, to: day).day ?? 0
            return offset / 7 + 1
        }
        let grouped = Dictionary(grouping: days) { groupIndex($0.day) }
        rows = grouped.keys.sorted().compactMap { number in
            guard let group = grouped[number], let first = group.first, let last = group.last else { return nil }
            let offs = group.map(\.off)
            return Row(
                id: number,
                number: number,
                firstDay: first.day,
                lastDay: last.day,
                days: group.count,
                averageWear: 24 * 3600 - offs.reduce(0, +) / Double(group.count),
                daysOnTarget: offs.count { $0 <= dailyOffLimit },
                maxOffTime: offs.max() ?? 0
            )
        }
    }
}
