import Foundation

/// A video's workout run on the watch alone, as a timer: no video, same exercises and rests.
/// It makes the same snapshots the phone sends, so the watch's workout screens and HealthKit
/// recording work unchanged.
@MainActor
final class TimerWorkout {
    let timeline: WorkoutTimeline
    let workoutID = UUID()
    let startedAt: Date
    /// Exercises marked "always skip" on the phone for this video.
    let skipping: Set<Int>
    private let clock = PlaybackClock()

    init(timeline: WorkoutTimeline, now: Date, skipping: Set<Int> = []) {
        self.timeline = timeline
        self.skipping = skipping
        startedAt = now
        clock.videoFailed(now: now)      // no video: count by itself
    }

    func snapshot(at now: Date) -> WorkoutSnapshot {
        tick(now: now)
        return WorkoutSnapshot(videoID: timeline.videoID, time: clock.time, isPlaying: clock.isPlaying,
                               sentAt: now, workoutID: workoutID, skipped: skipping.sorted())
    }

    /// Skip, Back and Pause; marking "always skip" needs the phone, so it isn't offered here.
    func apply(_ command: WatchCommand, now: Date) {
        tick(now: now)
        if command == .togglePlay {
            // With this `now`, not the wall clock's (keeps it testable and exact).
            clock.isPlaying ? clock.pause(now: now) : clock.play(now: now)
        } else {
            clock.apply(command, timeline: timeline, skipping: skipping)
        }
    }

    func isFinished(at now: Date) -> Bool {
        tick(now: now)
        return clock.time >= (timeline.segments.last?.end ?? timeline.videoLength)
    }

    /// Advances the clock, jumping past an exercise on the skip list as soon as it starts.
    private func tick(now: Date) {
        clock.tick(now: now)
        if let target = timeline.autoSkipTarget(at: clock.time, skipping: skipping) { clock.seek(to: target) }
    }
}

extension WorkoutRecord {
    static func walk(id: UUID, brisk: Bool, start: Date, end: Date) -> WorkoutRecord {
        WorkoutRecord(id: id, kind: .walk, videoID: nil, title: brisk ? "Brisk walk" : "Easy walk", start: start,
                      duration: end.timeIntervalSince(start), exercisesDone: nil, exerciseCount: nil,
                      activeEnergy: nil, averageHeartRate: nil, dumbbellKg: nil)
    }
}

/// The watch asking the phone to open a video workout (the video plays on the phone).
struct OpenVideoRequest: Equatable {
    let videoID: String

    private static let key = "openVideo"
    var message: [String: Any] { [Self.key: videoID] }

    init(videoID: String) { self.videoID = videoID }

    init?(message: [String: Any]) {
        guard let id = message[Self.key] as? String else { return nil }
        videoID = id
    }
}
