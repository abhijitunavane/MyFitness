import Foundation

/// Runs a video's workout as a timer on the watch alone: ticks `TimerWorkout` and feeds its
/// snapshots to `WorkoutManager`, exactly as the phone's snapshots would be.
@MainActor
final class WatchTimerRunner: ObservableObject {
    @Published private(set) var snapshot: WorkoutSnapshot?
    @Published private(set) var timeline: WorkoutTimeline?
    private var workout: TimerWorkout?
    private var ticker: Task<Void, Never>?

    func start(_ timeline: WorkoutTimeline) {
        guard workout == nil else { return }
        let w = TimerWorkout(timeline: timeline, now: Date(), skipping: SkipStore.shared.skipped(timeline.videoID))
        workout = w
        self.timeline = timeline
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                self?.tick(now: Date())
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
    }

    func handle(_ command: WatchCommand) {
        guard let workout else { return }
        if command == .end { return stop() }
        workout.apply(command, now: Date())
        tick(now: Date())
    }

    func stop() {
        ticker?.cancel()
        ticker = nil
        workout = nil
        snapshot = nil
        timeline = nil
        WorkoutManager.shared.follow(nil, timeline: nil, activity: .timer)
    }

    private func tick(now: Date) {
        guard let workout else { return }
        if workout.isFinished(at: now) {
            // One last look past the end, so the "done" tap plays before the workout closes.
            WorkoutManager.shared.follow(workout.snapshot(at: now), timeline: workout.timeline, activity: .timer)
            return stop()
        }
        let s = workout.snapshot(at: now)
        snapshot = s
        WorkoutManager.shared.follow(s, timeline: workout.timeline, activity: .timer)
    }
}
