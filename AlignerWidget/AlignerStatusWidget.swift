import AppIntents
import SwiftUI
import WidgetKit

// MARK: - Timeline

struct AlignerEntry: TimelineEntry {
    let date: Date
    let snapshot: AlignerSnapshot

    var isOut: Bool { snapshot.isOut }
    var used: TimeInterval { snapshot.usedOffTime(at: date) }
    var isOverLimit: Bool { used >= dailyOffLimit }
    var remaining: TimeInterval { max(0, dailyOffLimit - used) }
    var progress: Double { min(used / dailyOffLimit, 1) }

    /// Moment the limit runs out — only meaningful while the aligners are out.
    var limitReachedAt: Date { snapshot.limitReachedAt(from: date) }

    /// Range for live countdowns: its length is the daily limit and it ends when the limit runs out,
    /// so a timer-driven progress view shows the share of the limit already used.
    var limitRange: ClosedRange<Date> {
        limitReachedAt.addingTimeInterval(-dailyOffLimit)...limitReachedAt
    }

    var tint: Color {
        if isOverLimit { return .red }
        if used >= dailyOffLimit * 0.75 { return .orange }
        return isOut ? .orange : .green
    }
}

struct AlignerTimelineProvider: TimelineProvider {
    func placeholder(in context: Context) -> AlignerEntry {
        AlignerEntry(date: .now, snapshot: .preview)
    }

    func getSnapshot(in context: Context, completion: @escaping (AlignerEntry) -> Void) {
        let snapshot = context.isPreview ? AlignerSnapshot.preview : AlignerSnapshot.load()
        completion(AlignerEntry(date: .now, snapshot: snapshot))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<AlignerEntry>) -> Void) {
        let now = Date.now
        let snapshot = AlignerSnapshot.load()
        var dates = [now]

        // While out, the widget switches to its "over the limit" look exactly when the limit runs out.
        if snapshot.isOut {
            let limit = snapshot.limitReachedAt(from: now)
            if limit > now { dates.append(limit) }
        }
        // The daily counter resets at midnight.
        let today = Calendar.current.startOfDay(for: now)
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: today) ?? now.addingTimeInterval(24 * 60 * 60)
        dates.append(tomorrow)

        let entries = dates.map { AlignerEntry(date: $0, snapshot: snapshot) }
        completion(Timeline(entries: entries, policy: .after(tomorrow)))
    }
}

extension AlignerSnapshot {
    /// Sample state for the widget gallery.
    static var preview: AlignerSnapshot {
        let now = Date.now
        return AlignerSnapshot(
            offSince: nil,
            day: Calendar.current.startOfDay(for: now),
            completedOffTime: 50 * 60,
            schedule: TraySchedule(
                startDate: Calendar.current.date(byAdding: .day, value: -60, to: now) ?? now,
                totalTrays: 20,
                daysPerTray: 14
            )
        )
    }
}

// MARK: - Widget

struct AlignerStatusWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "AlignerStatus", provider: AlignerTimelineProvider()) { entry in
            AlignerWidgetView(entry: entry)
        }
        .configurationDisplayName("Aligner Timer")
        .description("Time left without aligners today, with a button to take them out or put them in.")
        .supportedFamilies([
            .systemSmall, .systemMedium,
            .accessoryCircular, .accessoryRectangular, .accessoryInline,
        ])
    }
}

struct AlignerWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: AlignerEntry

    var body: some View {
        Group {
            switch family {
            case .systemMedium: MediumView(entry: entry)
            case .accessoryCircular: CircularAccessoryView(entry: entry)
            case .accessoryRectangular: RectangularAccessoryView(entry: entry)
            case .accessoryInline: InlineAccessoryView(entry: entry)
            default: SmallView(entry: entry)
            }
        }
        .containerBackground(.fill.tertiary, for: .widget)
    }
}

// MARK: - Building blocks

/// Time left (or over the limit), live-updating while the aligners are out.
private struct RemainingText: View {
    let entry: AlignerEntry

    var body: some View {
        Group {
            if entry.isOverLimit {
                if entry.isOut {
                    // Counts up from the moment the limit ran out.
                    Text(entry.limitReachedAt, style: .timer)
                } else {
                    Text("+\((entry.used - dailyOffLimit).hourMinuteString)")
                }
            } else if entry.isOut {
                Text(timerInterval: entry.limitRange, countsDown: true)
            } else {
                Text(entry.remaining.hourMinuteString)
            }
        }
        .monospacedDigit()
        .foregroundStyle(entry.isOverLimit ? .red : .primary)
    }
}

/// Share of the daily limit already used, live-updating while the aligners are out.
private struct LimitGauge: View {
    let entry: AlignerEntry

    var body: some View {
        if entry.isOut && !entry.isOverLimit {
            ProgressView(timerInterval: entry.limitRange, countsDown: false) {
                EmptyView()
            } currentValueLabel: {
                EmptyView()
            }
        } else {
            ProgressView(value: entry.progress)
        }
    }
}

private struct ToggleButton: View {
    let entry: AlignerEntry

    var body: some View {
        Button(intent: SetAlignersOutIntent(value: !entry.isOut)) {
            Label(
                entry.isOut ? "Put In" : "Take Out",
                systemImage: entry.isOut ? "checkmark.circle.fill" : "timer"
            )
            .font(.caption.bold())
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .tint(entry.isOut ? .green : .orange)
    }
}

private struct StatusTitle: View {
    let entry: AlignerEntry

    var body: some View {
        Text(entry.isOut ? "Aligners out" : "Aligners in")
            .font(.caption)
            .foregroundStyle(entry.isOut ? .orange : .secondary)
    }
}

// MARK: - Families

private struct SmallView: View {
    let entry: AlignerEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            StatusTitle(entry: entry)
            RemainingText(entry: entry)
                .font(.system(.title, design: .rounded, weight: .bold))
                .minimumScaleFactor(0.6)
                .lineLimit(1)
                .invalidatableContent()
            LimitGauge(entry: entry)
                .tint(entry.tint)
            Spacer(minLength: 0)
            ToggleButton(entry: entry)
        }
    }
}

private struct MediumView: View {
    let entry: AlignerEntry

    var body: some View {
        HStack(spacing: 16) {
            SmallView(entry: entry)
            Divider()
            TrayInfo(entry: entry)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct TrayInfo: View {
    let entry: AlignerEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let schedule = entry.snapshot.schedule {
                let tray = schedule.currentTray(on: entry.date)
                if tray == 0 {
                    Text("Treatment starts")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(schedule.startDate, format: .dateTime.day().month())
                        .font(.headline)
                } else if tray > schedule.totalTrays {
                    Label("Plan complete", systemImage: "checkmark.seal.fill")
                        .font(.headline)
                        .foregroundStyle(.green)
                } else {
                    Text("Tray")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("\(tray) of \(schedule.totalTrays)")
                        .font(.system(.title2, design: .rounded, weight: .bold))
                    ProgressView(value: Double(tray - 1), total: Double(schedule.totalTrays))
                    Spacer(minLength: 0)
                    if tray < schedule.totalTrays {
                        let next = schedule.firstDay(ofTray: tray + 1)
                        Text("Next: \(next, format: .dateTime.day().month())")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("Last tray")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            } else {
                Text("No treatment plan")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("Set it up in the Schedule tab")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
    }
}

private struct CircularAccessoryView: View {
    let entry: AlignerEntry

    var body: some View {
        ZStack {
            AccessoryWidgetBackground()
            LimitGauge(entry: entry)
                .progressViewStyle(.circular)
                .padding(3)
            Image(systemName: entry.isOut ? "timer" : "checkmark")
                .font(.title3.bold())
        }
        .widgetAccentable()
    }
}

private struct RectangularAccessoryView: View {
    let entry: AlignerEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(entry.isOut ? "Aligners out" : "Aligners in")
                .font(.headline)
                .widgetAccentable()
            HStack(spacing: 4) {
                RemainingText(entry: entry)
                Text(entry.isOverLimit ? "over limit" : "left")
                    .foregroundStyle(.secondary)
            }
            LimitGauge(entry: entry)
        }
    }
}

private struct InlineAccessoryView: View {
    let entry: AlignerEntry

    var body: some View {
        if entry.isOut {
            Label {
                RemainingText(entry: entry)
            } icon: {
                Image(systemName: "timer")
            }
        } else {
            Label("\(entry.remaining.hourMinuteString) left without aligners", systemImage: "checkmark.circle")
        }
    }
}

// MARK: - Previews

#Preview("Small", as: .systemSmall) {
    AlignerStatusWidget()
} timeline: {
    AlignerEntry(date: .now, snapshot: .preview)
    AlignerEntry(date: .now, snapshot: {
        var out = AlignerSnapshot.preview
        out.offSince = .now.addingTimeInterval(-20 * 60)
        return out
    }())
}

#Preview("Medium", as: .systemMedium) {
    AlignerStatusWidget()
} timeline: {
    AlignerEntry(date: .now, snapshot: .preview)
}

#Preview("Rectangular", as: .accessoryRectangular) {
    AlignerStatusWidget()
} timeline: {
    AlignerEntry(date: .now, snapshot: .preview)
}
