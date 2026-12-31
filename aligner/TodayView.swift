import SwiftUI
import SwiftData
import AppIntents

/// Main screen: tracks time without aligners against the daily limit.
struct TodayView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \OffSession.start, order: .reverse) private var sessions: [OffSession]
    @State private var showMirror = false
    @State private var showSettings = false
    @State private var isAddingSession = false
    @State private var editedSession: OffSession?

    private var activeSession: OffSession? { sessions.first { $0.end == nil } }

    var body: some View {
        NavigationStack {
            TimelineView(.periodic(from: .now, by: 1)) { timeline in
                content(now: timeline.date)
            }
            .navigationTitle("Today")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Settings", systemImage: "gearshape") { showSettings = true }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Add Session", systemImage: "plus") { isAddingSession = true }
                }
            }
            .fullScreenCover(isPresented: $showMirror) {
                MirrorView()
            }
            .sheet(isPresented: $showSettings) {
                SettingsView()
            }
            .sheet(isPresented: $isAddingSession) {
                SessionEditor(session: nil)
            }
            .sheet(item: $editedSession) { session in
                SessionEditor(session: session)
            }
        }
        .task {
            let now = Date.now
            let used = sessions.totalOffTime(on: now, now: now)
            await LiveActivityController.sync(
                offSince: activeSession?.start,
                limitReachedAt: now.addingTimeInterval(dailyOffLimit - used)
            )
        }
    }

    private func content(now: Date) -> some View {
        let used = sessions.totalOffTime(on: now, now: now)
        let todaySessions = sessions.filter {
            $0.end == nil || Calendar.current.isDate($0.start, inSameDayAs: now)
        }

        return List {
            Section {
                VStack(spacing: 20) {
                    LimitRing(used: used, isOff: activeSession != nil)

                    toggleButton()

                    Button("Open Mirror", systemImage: "person.crop.square") {
                        showMirror = true
                    }
                    .buttonStyle(.bordered)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical)
            }

            Section("Removed Today") {
                if todaySessions.isEmpty {
                    Text("Aligners haven't been removed today")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(todaySessions) { session in
                        Button {
                            editedSession = session
                        } label: {
                            SessionRow(session: session, now: now)
                        }
                        .tint(.primary)
                    }
                    .onDelete { offsets in
                        for index in offsets {
                            context.delete(todaySessions[index])
                        }
                        Task { await AlignerStore.sessionsChanged(context) }
                    }
                }
            }

            Section("Last 7 Days") {
                ForEach(0..<7, id: \.self) { offset in
                    let day = Calendar.current.date(byAdding: .day, value: -offset, to: now) ?? now
                    let total = sessions.totalOffTime(on: day, now: now)
                    HStack {
                        Text(day, format: .dateTime.weekday(.wide).day().month())
                        Spacer()
                        Text(total.clockString)
                            .monospacedDigit()
                            .foregroundStyle(total > dailyOffLimit ? .red : .secondary)
                    }
                }
            }

            Section("Tip of the Day") {
                TipRow(tip: Tip.ofTheDay(now))
            }
        }
    }

    private func toggleButton() -> some View {
        let isOff = activeSession != nil
        return Button {
            Task { await AlignerStore.setOut(!isOff, context: context) }
            // Lets Siri learn the routine and suggest the matching shortcut.
            if isOff {
                IntentDonationManager.shared.donate(intent: PutAlignersInIntent())
            } else {
                IntentDonationManager.shared.donate(intent: TakeAlignersOutIntent())
            }
        } label: {
            Text(isOff ? "Put Aligners In" : "Take Aligners Out")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .tint(isOff ? .green : .orange)
    }
}

/// Circular progress showing how much of today's off-time is left.
struct LimitRing: View {
    let used: TimeInterval
    let isOff: Bool

    private var isOverLimit: Bool { used >= dailyOffLimit }
    private var progress: Double { min(used / dailyOffLimit, 1) }

    private var color: Color {
        if isOverLimit { return .red }
        if used >= dailyOffLimit * 0.75 { return .orange }
        return .green
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(color.opacity(0.2), lineWidth: 18)
            Circle()
                .trim(from: 0, to: progress)
                .stroke(color, style: StrokeStyle(lineWidth: 18, lineCap: .round))
                .rotationEffect(.degrees(-90))

            VStack(spacing: 4) {
                Text(isOff ? "Aligners out" : "Aligners in")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text(isOverLimit
                     ? "+" + (used - dailyOffLimit).clockString
                     : (dailyOffLimit - used).clockString)
                    .font(.system(.largeTitle, design: .rounded, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(isOverLimit ? .red : .primary)
                Text(isOverLimit ? "over the limit" : "left of \(dailyOffLimit.hoursMinutesString)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: 240, height: 240)
        .animation(.default, value: progress)
    }
}

private struct SessionRow: View {
    let session: OffSession
    let now: Date

    var body: some View {
        HStack {
            Image(systemName: session.end == nil ? "timer" : "clock")
                .foregroundStyle(session.end == nil ? .orange : .secondary)
            if let end = session.end {
                Text("\(session.start, format: .dateTime.hour().minute()) – \(end, format: .dateTime.hour().minute())")
            } else {
                Text("\(session.start, format: .dateTime.hour().minute()) – now")
            }
            Spacer()
            Text(((session.end ?? now).timeIntervalSince(session.start)).clockString)
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
    }
}

#Preview {
    TodayView()
        .modelContainer(for: [OffSession.self, TreatmentPlan.self], inMemory: true)
}
