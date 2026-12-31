import Foundation
import SwiftData
import WidgetKit

/// Single place that changes the "aligners out" state, used by the app UI and by
/// `SetAlignersOutIntent` (widgets, Live Activity, Control Center).
enum AlignerStore {
    /// Shared container so intents running in the background see the same data as the UI.
    static let container: ModelContainer = {
        do {
            return try ModelContainer(for: OffSession.self, TreatmentPlan.self)
        } catch {
            fatalError("Could not create the SwiftData container: \(error)")
        }
    }()

    /// Connects the shared intent to this app's storage. Call once at launch.
    static func installIntentHandler() {
        AlignerActions.setOut = { out in
            await setOut(out, context: container.mainContext)
        }
    }

    /// Takes the aligners out or puts them in. Does nothing if already in that state,
    /// so a stale widget tap can't start a second session.
    static func setOut(_ out: Bool, context: ModelContext) async {
        let now = Date.now
        let sessions = (try? context.fetch(FetchDescriptor<OffSession>())) ?? []
        let active = sessions.first { $0.end == nil }

        if out {
            guard active == nil else { return }
            let remaining = dailyOffLimit - sessions.totalOffTime(on: now, now: now)
            context.insert(OffSession(start: now))
            save(context)
            await LiveActivityController.start(offSince: now, limitReachedAt: now.addingTimeInterval(remaining))
            await ReminderScheduler.scheduleOffLimitReminders(remaining: remaining)
        } else {
            guard let active else { return }
            active.end = now
            save(context)
            ReminderScheduler.cancelOffLimitReminders()
            await LiveActivityController.stop()
        }
    }

    /// Call after sessions were edited, added or deleted by hand, or the daily limit changed:
    /// saves, then brings the widgets, Live Activity and limit reminders in line with the data.
    static func sessionsChanged(_ context: ModelContext) async {
        try? context.save()
        publishSnapshot(context: context, force: true)

        let now = Date.now
        let sessions = (try? context.fetch(FetchDescriptor<OffSession>())) ?? []
        if let active = sessions.first(where: { $0.end == nil }) {
            // Off-time already includes the ongoing session up to now.
            let remaining = dailyOffLimit - sessions.totalOffTime(on: now, now: now)
            await LiveActivityController.start(offSince: active.start, limitReachedAt: now.addingTimeInterval(remaining))
            await ReminderScheduler.scheduleOffLimitReminders(remaining: remaining)
        } else {
            ReminderScheduler.cancelOffLimitReminders()
            await LiveActivityController.stop()
        }
    }

    /// Saves pending changes and refreshes the widgets.
    static func save(_ context: ModelContext) {
        try? context.save()
        publishSnapshot(context: context)
    }

    /// Writes the state the widgets and controls read, then asks the system to redraw them.
    /// `force` redraws even if the snapshot is unchanged, e.g. after the daily limit changed.
    static func publishSnapshot(context: ModelContext, force: Bool = false) {
        let snapshot = currentSnapshot(context: context)
        guard force || snapshot != AlignerSnapshot.load() else { return }
        snapshot.save()
        WidgetCenter.shared.reloadAllTimelines()
        ControlCenter.shared.reloadAllControls()
    }

    /// Current state in the compact form used by widgets, controls and Siri answers.
    static func currentSnapshot(context: ModelContext, now: Date = .now) -> AlignerSnapshot {
        let sessions = (try? context.fetch(FetchDescriptor<OffSession>())) ?? []
        let plan = try? context.fetch(FetchDescriptor<TreatmentPlan>()).first
        return AlignerSnapshot(
            offSince: sessions.first { $0.end == nil }?.start,
            day: Calendar.current.startOfDay(for: now),
            completedOffTime: sessions.filter { $0.end != nil }.totalOffTime(on: now, now: now),
            schedule: plan?.schedule
        )
    }
}
