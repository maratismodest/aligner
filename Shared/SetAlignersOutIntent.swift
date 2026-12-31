import AppIntents

/// Takes the aligners out (`value == true`) or puts them back in.
/// Used by the widget buttons, the Live Activity button and the Control Center toggle.
///
/// As a `LiveActivityIntent` it always runs in the app's process — even when triggered
/// from the widget extension — so it can update SwiftData and start the Live Activity
/// from the background.
struct SetAlignersOutIntent: SetValueIntent, LiveActivityIntent {
    static let title: LocalizedStringResource = "Aligners Out"
    static let description = IntentDescription("Starts or stops the timer for time without aligners.")

    @Parameter(title: "Aligners Out")
    var value: Bool

    init() {}

    init(value: Bool) {
        self.value = value
    }

    func perform() async throws -> some IntentResult {
        await AlignerActions.setOut?(value)
        return .result()
    }
}

/// Bridge from the shared intent to app-only code (SwiftData, notifications).
/// The app installs the handler at launch; it stays `nil` in the widget extension.
@MainActor
enum AlignerActions {
    static var setOut: ((Bool) async -> Void)?
}
