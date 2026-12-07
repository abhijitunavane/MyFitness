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

@Suite("A workout that has ended isn't started again")
struct EndedWorkoutsTests {
    @Test func anEndedWorkoutCantStartAgain() {
        var ended = EndedWorkouts()
        let id = UUID()
        #expect(ended.allowsStart(id))
        ended.markEnded(id)
        #expect(!ended.allowsStart(id))
        #expect(ended.allowsStart(UUID()))
    }

    @Test func unidentifiedWorkoutsAreNeverBlocked() {
        var ended = EndedWorkouts()
        ended.markEnded(WorkoutSnapshot.unidentified)
        #expect(ended.allowsStart(WorkoutSnapshot.unidentified))
    }

    @Test func remembersOnlyTheRecentOnes() {
        var ended = EndedWorkouts()
        let first = UUID()
        ended.markEnded(first)
        for _ in 0..<EndedWorkouts.capacity { ended.markEnded(UUID()) }
        #expect(ended.allowsStart(first))
    }
}

@Suite("Always-skip lists reach the watch")
struct SkipListsSyncTests {
    @Test func roundTripsThroughAMessage() throws {
        let lists = SkipLists(["WxAkMuXERBE": [4, 2], "cbKkB3POqaY": []])
        let back = try #require(SkipLists(message: lists.message))
        #expect(back == lists)
        #expect(back.lists["WxAkMuXERBE"] == [2, 4])
    }

    @Test func travelsAlongsideASnapshotInTheSameContext() throws {
        let snapshot = WorkoutSnapshot(videoID: "x", time: 3, isPlaying: true, sentAt: t0)
        let context = SkipLists(["x": [1]]).merged(into: snapshot.message)
        #expect(WorkoutSnapshot(message: context) == snapshot)
        #expect(SkipLists(message: context)?.lists["x"] == [1])
        #expect(SkipLists(message: snapshot.message) == nil)
    }

    @Test func storeCanBeReplacedWholesale() {
        let defaults = UserDefaults(suiteName: "skip-sync-\(UUID())")!
        let store = SkipStore(defaults: defaults)
        store.add(9, videoID: "old")
        store.replaceAll(with: SkipLists(["x": [1, 3]]))
        #expect(store.skipped("x") == [1, 3])
        #expect(store.skipped("old").isEmpty)
        #expect(store.all == SkipLists(["x": [1, 3]]))
    }
}

@Suite("Timer workouts follow the always-skip list")
@MainActor
struct TimerAlwaysSkipTests {
    // cbKkB3POqaY round 1: exercise n starts at 15 + (n-1)*50.
    private func start(_ n: Int) -> Double { 15 + Double(n - 1) * 50 }

    @Test func snapshotsCarryTheSkipList() throws {
        let w = TimerWorkout(timeline: try bodyweight(), now: t0, skipping: [2])
        #expect(w.snapshot(at: at(1)).skipped == [2])
    }

    @Test func entersASkippedExerciseAndJumpsPastIt() throws {
        let w = TimerWorkout(timeline: try bodyweight(), now: t0, skipping: [2])
        let s = w.snapshot(at: at(start(2) + 0.5))
        #expect(abs(s.time - start(3)) < 0.001)
    }

    @Test func skipStepsOverSkippedExercises() throws {
        let w = TimerWorkout(timeline: try bodyweight(), now: t0, skipping: [2])
        _ = w.snapshot(at: at(start(1) + 5))
        w.apply(.skip, now: at(start(1) + 5))
        #expect(abs(w.snapshot(at: at(start(1) + 5)).time - (start(3) - 10)) < 0.001)   // the rest before ex 3
    }
}
