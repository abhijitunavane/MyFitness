import Foundation
import Testing

private final class Token {}
private func bodyweight() throws -> WorkoutTimeline {
    try #require(WorkoutTimeline.bundled("cbKkB3POqaY", bundle: Bundle(for: Token.self)))
}
private let t0 = Date(timeIntervalSinceReferenceDate: 20_000)
private func at(_ s: TimeInterval) -> Date { t0.addingTimeInterval(s) }

@Suite("Timer-only HIIT on the watch")
@MainActor
struct TimerWorkoutTests {
    @Test func countsFromTheStartAndSaysSoInItsSnapshot() throws {
        let w = TimerWorkout(timeline: try bodyweight(), now: t0)
        let s = w.snapshot(at: at(10))
        #expect(abs(s.time - 10) < 0.001)
        #expect(s.isPlaying)
        #expect(s.videoID == "cbKkB3POqaY")
        #expect(s.workoutID == w.workoutID)
        #expect(s.workoutID != WorkoutSnapshot.unidentified)
    }

    @Test func pauseStopsTheCount() throws {
        let w = TimerWorkout(timeline: try bodyweight(), now: t0)
        _ = w.snapshot(at: at(10))
        w.apply(.togglePlay, now: at(10))
        let paused = w.snapshot(at: at(40))
        #expect(abs(paused.time - 10) < 0.001)
        #expect(!paused.isPlaying)
    }

    @Test func skipGoesToTheNextExercise() throws {
        let t = try bodyweight()
        let w = TimerWorkout(timeline: t, now: t0)
        _ = w.snapshot(at: at(2))
        w.apply(.skip, now: at(2))
        #expect(w.snapshot(at: at(2)).time == t.firstExerciseStart)
    }

    @Test func finishesAfterTheLastExercise() throws {
        let t = try bodyweight()
        let w = TimerWorkout(timeline: t, now: t0)
        #expect(!w.isFinished(at: at(100)))
        #expect(w.isFinished(at: at(t.segments.last!.end + 1)))
    }
}

@Suite("Records of workouts started on the watch")
struct WatchRecordTests {
    @Test func walksAreNamedAndTimed() {
        let id = UUID()
        let brisk = WorkoutRecord.walk(id: id, brisk: true, start: t0, end: at(2700))
        #expect(brisk.kind == .walk)
        #expect(brisk.title == "Brisk walk")
        #expect(brisk.duration == 2700)
        #expect(brisk.videoID == nil)
        #expect(WorkoutRecord.walk(id: id, brisk: false, start: t0, end: at(60)).title == "Easy walk")
    }

    @Test func timerWorkoutsAreMarkedAsTimer() throws {
        let r = WorkoutRecord.video(id: UUID(), timeline: try bodyweight(), start: t0, end: at(100),
                                    segments: [], kind: .timer)
        #expect(r.kind == .timer)
        #expect(r.videoID == "cbKkB3POqaY")
    }
}

@Suite("Asking the iPhone to open a video")
struct OpenVideoRequestTests {
    @Test func roundTrips() throws {
        let r = OpenVideoRequest(videoID: "WxAkMuXERBE")
        #expect(try #require(OpenVideoRequest(message: r.message)) == r)
    }

    @Test func isNotConfusedWithOtherMessages() {
        #expect(OpenVideoRequest(message: WatchCommand.skip.message) == nil)
        #expect(WatchCommand(message: OpenVideoRequest(videoID: "x").message) == nil)
    }
}
