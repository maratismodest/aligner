import AppIntents
import SwiftUI
import WidgetKit

/// Control Center / Lock Screen / Action button toggle: aligners out ↔ in.
struct AlignerControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "AlignerToggle", provider: ValueProvider()) { isOut in
            ControlWidgetToggle("Aligners", isOn: isOut, action: SetAlignersOutIntent()) { isOn in
                Label(isOn ? "Out" : "In", systemImage: isOn ? "timer" : "checkmark.circle")
            }
            .tint(.orange)
        }
        .displayName("Aligners Out")
        .description("Start or stop the timer for time without aligners.")
    }

    struct ValueProvider: ControlValueProvider {
        var previewValue: Bool { false }

        func currentValue() async throws -> Bool {
            AlignerSnapshot.load().isOut
        }
    }
}
