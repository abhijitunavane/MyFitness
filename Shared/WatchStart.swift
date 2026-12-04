import Foundation

/// A video's workout run on the watch alone, as a timer: no video, same exercises and rests.
/// It makes the same snapshots the phone sends, so the watch's workout screens and HealthKit
/// recording work unchanged.
@MainActor
final class TimerWorkout {
    let timeline: WorkoutTimeline
    let workoutID = UUID()
    let startedAt: Date
    private let clock = PlaybackClock()

    init(timeline: WorkoutTimeline, now: Date) {
        self.timeline = timeline
        startedAt = now
        clock.videoFailed(now: now)      // no video: count by itself
    }

    func snapshot(at now: Date) -> WorkoutSnapshot {
        clock.tick(now: now)
        return WorkoutSnapshot(videoID: timeline.videoID, time: clock.time, isPlaying: clock.isPlaying,
                               sentAt: now, workoutID: workoutID)
    }

    /// Skip, Back and Pause; Always skip isn't offered without the phone's skip list.
    func apply(_ command: WatchCommand, now: Date) {
        clock.tick(now: now)
        if command == .togglePlay {
            // With this `now`, not the wall clock's (keeps it testable and exact).
            clock.isPlaying ? clock.pause(now: now) : clock.play(now: now)
        } else {
            clock.apply(command, timeline: timeline)
        }
    }

    func isFinished(at now: Date) -> Bool {
        clock.tick(now: now)
        return clock.time >= (timeline.segments.last?.end ?? timeline.videoLength)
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
