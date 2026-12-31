import SwiftUI
import SwiftData

/// Adds a forgotten off-session or corrects the times of an existing one.
struct SessionEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var allSessions: [OffSession]

    /// `nil` to add a new, already finished session.
    let session: OffSession?

    @State private var start: Date
    @State private var end: Date
    /// Only for the ongoing session: keep it running instead of setting an end time.
    @State private var stillOut: Bool

    init(session: OffSession?) {
        self.session = session
        let now = Date.now
        _start = State(initialValue: session?.start ?? now.addingTimeInterval(-30 * 60))
        _end = State(initialValue: session?.end ?? now)
        _stillOut = State(initialValue: session != nil && session?.end == nil)
    }

    private var isOngoing: Bool { session != nil && session?.end == nil }
    private var effectiveEnd: Date? { stillOut ? nil : end }

    /// First problem that prevents saving, if any.
    private var validationError: LocalizedStringResource? {
        let now = Date.now
        if start > now { return "The start can't be in the future." }
        if let effectiveEnd {
            if effectiveEnd > now { return "The end can't be in the future." }
            if effectiveEnd <= start { return "The end must be after the start." }
        }
        let overlaps = allSessions.contains { other in
            guard other.persistentModelID != session?.persistentModelID else { return false }
            let otherEnd = other.end ?? now
            let thisEnd = effectiveEnd ?? now
            return start < otherEnd && other.start < thisEnd
        }
        if overlaps { return "This time overlaps another session." }
        return nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker("Taken out", selection: $start, in: ...Date.now)
                    if isOngoing {
                        Toggle("Still out", isOn: $stillOut)
                    }
                    if !stillOut {
                        DatePicker("Put back in", selection: $end, in: ...Date.now)
                    }
                } footer: {
                    if let validationError {
                        Text(validationError)
                            .foregroundStyle(.red)
                    } else if let effectiveEnd {
                        Text("Without aligners: \(effectiveEnd.timeIntervalSince(start).clockString)")
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(session == nil ? "Add Session" : "Edit Session")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(validationError != nil)
                }
            }
        }
    }

    private func save() {
        if let session {
            session.start = start
            session.end = effectiveEnd
        } else {
            context.insert(OffSession(start: start, end: end))
        }
        Task { await AlignerStore.sessionsChanged(context) }
        dismiss()
    }
}

#Preview {
    SessionEditor(session: nil)
        .modelContainer(for: [OffSession.self, TreatmentPlan.self], inMemory: true)
}
