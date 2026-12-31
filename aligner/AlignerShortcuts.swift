import AppIntents
import SwiftData

// Siri and Shortcuts actions. Intent type names and phrases are a public contract once
// shipped: saved shortcuts reference the type names, Siri users learn the phrases.

/// "Take out aligners" — starts the timer, including the Live Activity.
nonisolated struct TakeAlignersOutIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Take Aligners Out"
    static let description = IntentDescription("Starts the timer for time without aligners.")
    static var supportedModes: IntentModes { .background }

    @MainActor
    func perform() async throws -> some ProvidesDialog {
        let context = AlignerStore.container.mainContext
        let before = AlignerStore.currentSnapshot(context: context)
        if let offSince = before.offSince {
            return .result(dialog: "Your aligners have been out since \(offSince.formatted(date: .omitted, time: .shortened)).")
        }

        await AlignerStore.setOut(true, context: context)
        let remaining = dailyOffLimit - before.usedOffTime(at: .now)
        if remaining <= 0 {
            return .result(dialog: "Timer started. You've already used today's time without aligners, so put them back soon.")
        }
        return .result(dialog: "Timer started. You have \(remaining.hoursMinutesString) left today.")
    }
}

/// "Put aligners in" — stops the timer and says how long they were out.
nonisolated struct PutAlignersInIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Put Aligners In"
    static let description = IntentDescription("Stops the timer for time without aligners.")
    static var supportedModes: IntentModes { .background }

    @MainActor
    func perform() async throws -> some ProvidesDialog {
        let context = AlignerStore.container.mainContext
        let now = Date.now
        guard let offSince = AlignerStore.currentSnapshot(context: context).offSince else {
            return .result(dialog: "Your aligners are already in.")
        }

        await AlignerStore.setOut(false, context: context)
        let outFor = now.timeIntervalSince(offSince).hoursMinutesString
        let used = AlignerStore.currentSnapshot(context: context).usedOffTime(at: now)
        if used > dailyOffLimit {
            return .result(dialog: "Done. They were out for \(outFor). You're \((used - dailyOffLimit).hoursMinutesString) over today's limit.")
        }
        return .result(dialog: "Done. They were out for \(outFor). \((dailyOffLimit - used).hoursMinutesString) left today.")
    }
}

/// "How much time is left" — today's remaining time without aligners.
nonisolated struct AlignerStatusIntent: AppIntent {
    static let title: LocalizedStringResource = "Time Left Without Aligners"
    static let description = IntentDescription("Tells how much time without aligners is left today.")
    static var supportedModes: IntentModes { .background }

    @MainActor
    func perform() async throws -> some ProvidesDialog {
        let snapshot = AlignerStore.currentSnapshot(context: AlignerStore.container.mainContext)
        let used = snapshot.usedOffTime(at: .now)

        if used > dailyOffLimit {
            let over = (used - dailyOffLimit).hoursMinutesString
            return snapshot.isOut
                ? .result(dialog: "Your aligners are out and you're \(over) over today's limit. Put them back in.")
                : .result(dialog: "You're \(over) over today's limit.")
        }
        let left = (dailyOffLimit - used).hoursMinutesString
        return snapshot.isOut
            ? .result(dialog: "Your aligners are out. \(left) left today.")
            : .result(dialog: "Your aligners are in. You have \(left) left without them today.")
    }
}

struct AlignerShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: TakeAlignersOutIntent(),
            phrases: [
                "Take out aligners in \(.applicationName)",
                "Start \(.applicationName) timer",
            ],
            shortTitle: "Take Aligners Out",
            systemImageName: "timer"
        )
        AppShortcut(
            intent: PutAlignersInIntent(),
            phrases: [
                "Put aligners in with \(.applicationName)",
                "Stop \(.applicationName) timer",
            ],
            shortTitle: "Put Aligners In",
            systemImageName: "checkmark.circle"
        )
        AppShortcut(
            intent: AlignerStatusIntent(),
            phrases: [
                "How much time is left in \(.applicationName)",
                "Check \(.applicationName)",
            ],
            shortTitle: "Time Left",
            systemImageName: "hourglass"
        )
    }
}
