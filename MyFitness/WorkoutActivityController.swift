import ActivityKit
import OSLog
import UIKit

private let log = Logger(subsystem: "com.abhicodes.myfitness", category: "live-activity")

/// Starts, updates and ends the video workout's Live Activity. Updates are sent only when
/// something visible changes (`WorkoutActivityState.differsEnough`), as ActivityKit limits them.
@MainActor
final class WorkoutActivityController {
    private var activity: Activity<WorkoutActivityAttributes>?
    /// The last state shown; set only once it was actually sent.
    private var sent: WorkoutActivityState?
    /// The last update or end, so each waits for the one before (ActivityKit calls can finish out of order).
    private var work: Task<Void, Never>?

    func update(_ timeline: WorkoutTimeline, time: Double, isPlaying: Bool, skipping: Set<Int>) {
        let state = WorkoutActivityState(timeline, time: time, isPlaying: isPlaying, now: Date(), skipping: skipping)
        if let sent, !state.differsEnough(from: sent) { return }
        if activity == nil {
            guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
            do {
                activity = try Activity.request(attributes: WorkoutActivityAttributes(workout: timeline.title),
                                                content: content(state))
                sent = state
            } catch {
                // Retried on the next tick (e.g. requested while the app was still in the background).
                log.error("Couldn't start the Live Activity: \(error.localizedDescription, privacy: .public)")
            }
            return
        }
        send(state)
    }

    /// The app is going to the background: the video pauses there and no more updates can be sent,
    /// so freeze the countdown instead of letting it run on past the exercise.
    func freeze() {
        guard let sent, activity != nil else { return }
        let frozen = sent.paused(at: Date())
        guard frozen != sent else { return }
        let id = UIApplication.shared.beginBackgroundTask(withName: "Live Activity")
        send(frozen)
        let previous = work
        Task {
            await previous?.value
            UIApplication.shared.endBackgroundTask(id)
        }
    }

    /// Ends activities left on the lock screen by a workout the app didn't close itself
    /// (the app was killed mid-workout). Called at launch, before any workout opens.
    static func endLeftovers() {
        for activity in Activity<WorkoutActivityAttributes>.activities {
            Task { await activity.end(nil, dismissalPolicy: .immediate) }
        }
    }

    func end() {
        guard let activity else { return }
        let final = sent.map(content)
        let previous = work
        work = Task {
            await previous?.value
            await activity.end(final, dismissalPolicy: .immediate)
        }
        self.activity = nil
        sent = nil
    }

    private func send(_ state: WorkoutActivityState) {
        guard let activity else { return }
        sent = state
        let previous = work
        let c = content(state)
        work = Task {
            await previous?.value
            await activity.update(c)
        }
    }

    /// Past the segment's end with no update, the system greys the activity out (`isStale`).
    private func content(_ state: WorkoutActivityState) -> ActivityContent<WorkoutActivityState> {
        let stale = state.pausedRemaining == nil && state.phase != .finished ? state.endsAt.addingTimeInterval(3) : nil
        return ActivityContent(state: state, staleDate: stale)
    }
}
