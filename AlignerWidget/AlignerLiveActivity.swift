#if os(iOS)
import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

/// Lock Screen and Dynamic Island timer for the time without aligners.
struct AlignerLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: AlignerActivityAttributes.self) { context in
            LockScreenView(state: context.state, isOverLimit: context.isStale)
                .padding()
                .activityBackgroundTint(Color.black.opacity(0.75))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let state = context.state
            let isOverLimit = context.isStale
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Text("Out")
                        .foregroundStyle(.orange)
                        .font(.headline)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    RemainingText(state: state, isOverLimit: isOverLimit)
                        .font(.title2.bold())
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 6) {
                        LimitProgress(state: state, isOverLimit: isOverLimit)
                        HStack {
                            Text(isOverLimit ? "Limit reached — put your aligners in" : "Until the daily limit")
                                .font(.caption)
                                .foregroundStyle(isOverLimit ? .red : .secondary)
                            Spacer()
                            PutInButton()
                        }
                    }
                }
            } compactLeading: {
                LimitRing(state: state, isOverLimit: isOverLimit)
            } compactTrailing: {
                RemainingText(state: state, isOverLimit: isOverLimit)
                    .frame(maxWidth: 52)
            } minimal: {
                LimitRing(state: state, isOverLimit: isOverLimit)
            }
            .keylineTint(.orange)
        }
    }
}

private struct LockScreenView: View {
    let state: AlignerActivityAttributes.ContentState
    let isOverLimit: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Aligners out")
                        .font(.headline)
                        .foregroundStyle(isOverLimit ? .red : .orange)
                    Text("since \(state.offSince, format: .dateTime.hour().minute()) · \(Text(state.offSince, style: .timer))")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.7))
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    RemainingText(state: state, isOverLimit: isOverLimit)
                        .font(.title.bold())
                    Text(isOverLimit ? "limit reached" : "left")
                        .font(.caption)
                        .foregroundStyle(isOverLimit ? .red : .white.opacity(0.7))
                }
            }
            HStack(spacing: 12) {
                LimitProgress(state: state, isOverLimit: isOverLimit)
                PutInButton()
            }
        }
        .foregroundStyle(.white)
    }
}

/// Ends the session right from the Lock Screen or Dynamic Island.
private struct PutInButton: View {
    var body: some View {
        Button(intent: SetAlignersOutIntent(value: false)) {
            Label("Put In", systemImage: "checkmark")
                .font(.caption.bold())
        }
        .buttonStyle(.borderedProminent)
        .tint(.green)
    }
}

/// Countdown to the limit; once it's reached, the system re-renders the
/// activity as stale and this shows how long the limit has been exceeded.
private struct RemainingText: View {
    let state: AlignerActivityAttributes.ContentState
    let isOverLimit: Bool

    var body: some View {
        Group {
            if isOverLimit {
                Text(state.limitReachedAt, style: .timer)
                    .foregroundStyle(.red)
            } else {
                Text(timerInterval: state.offSince...state.limitReachedAt, countsDown: true)
            }
        }
        .monospacedDigit()
        .multilineTextAlignment(.trailing)
    }
}

private struct LimitProgress: View {
    let state: AlignerActivityAttributes.ContentState
    let isOverLimit: Bool

    var body: some View {
        if isOverLimit {
            ProgressView(value: 1)
                .tint(.red)
        } else {
            ProgressView(timerInterval: state.offSince...state.limitReachedAt, countsDown: false) {
                EmptyView()
            } currentValueLabel: {
                EmptyView()
            }
            .tint(.orange)
        }
    }
}

/// Small circular progress for the compact and minimal Dynamic Island.
private struct LimitRing: View {
    let state: AlignerActivityAttributes.ContentState
    let isOverLimit: Bool

    var body: some View {
        Group {
            if isOverLimit {
                ProgressView(value: 1)
                    .tint(.red)
            } else {
                ProgressView(timerInterval: state.offSince...state.limitReachedAt, countsDown: false) {
                    EmptyView()
                } currentValueLabel: {
                    EmptyView()
                }
                .tint(.orange)
            }
        }
        .progressViewStyle(.circular)
    }
}

#Preview("Lock Screen", as: .content, using: AlignerActivityAttributes()) {
    AlignerLiveActivity()
} contentStates: {
    AlignerActivityAttributes.ContentState(offSince: .now.addingTimeInterval(-25 * 60), limitReachedAt: .now.addingTimeInterval(50 * 60))
}
#endif
