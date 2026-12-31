import SwiftUI
import SwiftData

/// App settings; the daily wear time is stored in the App Group so widgets use it too.
struct SettingsView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    @AppStorage(AlignerSettings.dailyOffLimitKey, store: AlignerSettings.defaults)
    private var dailyOffLimit: Double = AlignerSettings.defaultDailyOffLimit

    /// Typical orthodontist prescriptions, in hours of wear per day.
    private let wearHourOptions: [Double] = [18, 19, 20, 20.5, 21, 21.5, 22, 22.5, 23]

    private var wearHours: Binding<Double> {
        Binding(
            get: { 24 - dailyOffLimit / 3600 },
            set: { dailyOffLimit = (24 - $0) * 3600 }
        )
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Wear aligners", selection: wearHours) {
                        ForEach(wearHourOptions, id: \.self) { hours in
                            Text((hours * 3600).hoursMinutesString).tag(hours)
                        }
                    }
                } header: {
                    Text("Daily Wear Time")
                } footer: {
                    Text("Time without aligners per day: \(dailyOffLimit.hoursMinutesString). Use the wear time your orthodontist prescribed.")
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .onChange(of: dailyOffLimit) {
                // The new limit moves the Live Activity countdown, reminders and widgets.
                Task { await AlignerStore.sessionsChanged(context) }
            }
        }
    }
}

#Preview {
    SettingsView()
}
