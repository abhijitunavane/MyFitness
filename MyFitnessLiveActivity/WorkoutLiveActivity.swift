import ActivityKit
import SwiftUI
import WidgetKit

@main
struct MyFitnessLiveActivityBundle: WidgetBundle {
    var body: some Widget {
        WorkoutLiveActivity()
        WaterWidget()
    }
}

/// The video workout on the lock screen and in the Dynamic Island: the exercise, a countdown
/// the system runs by itself, and what's next.
struct WorkoutLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: WorkoutActivityAttributes.self) { context in
            LockScreenView(workout: context.attributes.workout, state: context.state, isStale: context.isStale)
                .activityBackgroundTint(Theme.background)
                .activitySystemActionForegroundColor(Theme.work)
        } dynamicIsland: { context in
            let s = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Text(s.phase == .rest ? "REST" : "WORK")
                        .font(.caption.bold()).foregroundStyle(s.color)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Countdown(state: s).font(.title2.bold()).foregroundStyle(s.color)
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(s.title).font(.headline).lineLimit(1)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if let next = s.next {
                        Text("Next: \(next)").font(.caption).foregroundStyle(Theme.muted).lineLimit(1)
                    }
                }
            } compactLeading: {
                Image(systemName: s.phase == .rest ? "pause.circle.fill" : "flame.fill").foregroundStyle(s.color)
            } compactTrailing: {
                Countdown(state: s).foregroundStyle(s.color).frame(maxWidth: 44)
            } minimal: {
                Image(systemName: "flame.fill").foregroundStyle(s.color)
            }
        }
    }
}

private struct LockScreenView: View {
    let workout: String
    let state: WorkoutActivityState
    var isStale = false

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(label).font(.caption.bold()).foregroundStyle(state.color)
                Text(state.title).font(.title3.bold()).foregroundStyle(.white).lineLimit(1)
                if let next = state.next {
                    Text("Next: \(next)").font(.caption).foregroundStyle(Theme.muted).lineLimit(1)
                } else {
                    Text(workout).font(.caption).foregroundStyle(Theme.muted).lineLimit(1)
                }
            }
            Spacer()
            Countdown(state: state).font(.system(size: 34, weight: .bold)).foregroundStyle(state.color)
        }
        .padding(16)
    }

    private var label: String {
        if isStale { return "PAUSED · OPEN MYFITNESS" }
        if state.pausedRemaining != nil, state.phase != .finished { return "PAUSED" }
        switch state.phase {
        case .work: return "EXERCISE \(state.exercise) OF \(state.exerciseCount)"
        case .rest: return state.title == "Get ready" ? "STARTING" : "REST"
        case .finished: return "WORKOUT COMPLETE"
        }
    }
}

/// Counts down by itself while playing; shows the frozen time while paused.
private struct Countdown: View {
    let state: WorkoutActivityState

    var body: some View {
        if let paused = state.pausedRemaining {
            Text(paused.clockString).monospacedDigit()
        } else if state.phase == .finished {
            Image(systemName: "checkmark")
        } else {
            Text(timerInterval: Date.now...max(Date.now, state.endsAt), countsDown: true)
                .monospacedDigit().multilineTextAlignment(.trailing)
        }
    }
}

private extension WorkoutActivityState {
    var color: Color {
        switch phase {
        case .work, .finished: Theme.work
        case .rest: Theme.rest
        }
    }
}
