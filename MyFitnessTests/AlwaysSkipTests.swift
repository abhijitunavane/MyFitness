import Foundation
import Testing

private final class Token {}
private func dumbbells() throws -> WorkoutTimeline {
    try #require(WorkoutTimeline.bundled("WxAkMuXERBE", bundle: Bundle(for: Token.self)))
}
// WxAkMuXERBE: exercise n starts at 15 + (n-1)*60, works 50 s, rests 10 s.
private func start(_ n: Int) -> Double { 15 + Double(n - 1) * 60 }

@Suite("Always skip: the timeline jumps over skipped exercises")
struct AlwaysSkipTimelineTests {
    @Test func enteringASkippedExerciseJumpsToTheNextOneLeft() throws {
        let t = try dumbbells()
        #expect(t.autoSkipTarget(at: start(4) + 0.1, skipping: [4]) == start(5))
        #expect(t.autoSkipTarget(at: start(4) + 0.1, skipping: [4, 5]) == start(6))
    }

    @Test func nothingToDoOutsideSkippedExercises() throws {
        let t = try dumbbells()
        #expect(t.autoSkipTarget(at: start(3) + 10, skipping: [4]) == nil)
        #expect(t.autoSkipTarget(at: start(4) - 5, skipping: [4]) == nil)      // the rest before it plays
        #expect(t.autoSkipTarget(at: 5, skipping: [1]) == nil)                  // intro plays
    }

    @Test func skippingTheLastExercisesGoesToTheEnd() throws {
        let t = try dumbbells()
        let last = t.exerciseCount
        let end = try #require(t.segments.last?.end)
        #expect(t.autoSkipTarget(at: end - 10, skipping: [last]) == end)
    }

    @Test func upNextLeavesSkippedExercisesOut() throws {
        let t = try dumbbells()
        let p = t.position(at: start(3) + 10, skipping: [4])
        #expect(p.next?.exerciseNumber == 5)
        #expect(t.position(at: start(3) + 10, skipping: []).next?.exerciseNumber == 4)
    }

    @Test func skipButtonStepsOverSkippedExercises() throws {
        let t = try dumbbells()
        #expect(t.skipTarget(from: start(3) + 10, skipping: [4]) == start(5) - 10)    // the rest before ex 5
    }

    @Test func backStepsOverSkippedExercises() throws {
        let t = try dumbbells()
        // Within 3 s of exercise 5's start, Back goes to the previous exercise: 4 is skipped, so 3.
        #expect(t.backTarget(from: start(5) + 1, skipping: [4]) == start(3))
    }

    @Test func markingDuringAnExerciseMarksIt() throws {
        #expect(try dumbbells().exerciseToMark(at: start(7) + 20) == 7)
    }

    @Test func markingDuringARestMarksTheOneComing() throws {
        #expect(try dumbbells().exerciseToMark(at: start(8) - 4) == 8)
        #expect(try dumbbells().exerciseToMark(at: 3) == 1)                     // intro
    }

    @Test func nothingToMarkAfterTheEnd() throws {
        let t = try dumbbells()
        #expect(t.exerciseToMark(at: t.videoLength) == nil)
    }
}

@Suite("Always skip: remembered per video")
struct SkipStoreTests {
    private func store() -> SkipStore {
        let name = "skip-tests-\(UUID().uuidString)"
        return SkipStore(defaults: UserDefaults(suiteName: name)!)
    }

    @Test func remembersAndRestores() {
        let s = store()
        s.add(4, videoID: "WxAkMuXERBE")
        s.add(9, videoID: "WxAkMuXERBE")
        s.add(2, videoID: "cbKkB3POqaY")
        #expect(s.skipped("WxAkMuXERBE") == [4, 9])
        s.restore(4, videoID: "WxAkMuXERBE")
        #expect(s.skipped("WxAkMuXERBE") == [9])
        #expect(s.skipped("cbKkB3POqaY") == [2])
    }

    @Test func survivesARestart() {
        let defaults = UserDefaults(suiteName: "skip-tests-\(UUID().uuidString)")!
        SkipStore(defaults: defaults).add(4, videoID: "WxAkMuXERBE")
        #expect(SkipStore(defaults: defaults).skipped("WxAkMuXERBE") == [4])
    }
}

@Suite("Always skip: watch ↔ phone")
struct AlwaysSkipSyncTests {
    @Test func snapshotCarriesTheSkipListAndWorkout() throws {
        let id = UUID()
        let s = WorkoutSnapshot(videoID: "WxAkMuXERBE", time: 1, isPlaying: true, sentAt: .now,
                                workoutID: id, skipped: [4, 9])
        let back = try #require(WorkoutSnapshot(message: s.message))
        #expect(back.skipped == [4, 9])
        #expect(back.workoutID == id)
    }

    @Test func changingTheSkipListIsSentAtOnce() {
        let t0 = Date()
        let last = WorkoutSnapshot(videoID: "WxAkMuXERBE", time: 100, isPlaying: true, sentAt: t0)
        let new = WorkoutSnapshot(videoID: "WxAkMuXERBE", time: 100.1, isPlaying: true,
                                  sentAt: t0.addingTimeInterval(0.1), skipped: [4])
        #expect(SnapshotThrottle.shouldSend(new, lastSent: last))
    }

    @Test(arguments: [WatchCommand.alwaysSkip, .end])
    func newCommandsRoundTrip(_ c: WatchCommand) {
        #expect(WatchCommand(message: c.message) == c)
    }
}
