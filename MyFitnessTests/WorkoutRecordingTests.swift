import Foundation
import Testing

private let t0 = Date(timeIntervalSinceReferenceDate: 5_000)
private func at(_ s: TimeInterval) -> Date { t0.addingTimeInterval(s) }

private func work(_ n: Int, _ name: String, start: Double) -> Segment {
    Segment(kind: .work, name: name, block: "Workout", exerciseNumber: n, start: start, duration: 50)
}
private func rest(_ n: Int, start: Double) -> Segment {
    Segment(kind: .rest, name: "Rest", block: "Workout", exerciseNumber: n, start: start, duration: 10)
}

@Suite("Live metrics (watch → phone)")
struct LiveMetricsTests {
    @Test func roundTripsThroughAMessageDictionary() throws {
        let m = LiveMetrics(heartRate: 142, activeEnergy: 87.4, sentAt: t0)
        #expect(try #require(LiveMetrics(message: m.message)) == m)
    }

    @Test func roundTripsWithoutAHeartRateYet() throws {
        let m = LiveMetrics(heartRate: nil, activeEnergy: 0, sentAt: t0)
        #expect(try #require(LiveMetrics(message: m.message)) == m)
    }

    @Test func isNotConfusedWithOtherMessages() {
        #expect(LiveMetrics(message: WatchCommand.skip.message) == nil)
        #expect(LiveMetrics(message: WorkoutEnded.message) == nil)
        #expect(WatchCommand(message: LiveMetrics(heartRate: 1, activeEnergy: 1, sentAt: t0).message) == nil)
    }

    @Test func showsWholeNumbersAndDashesBeforeTheFirstReading() {
        #expect(LiveMetrics(heartRate: 141.6, activeEnergy: 87.9, sentAt: t0).heartRateText == "142")
        #expect(LiveMetrics(heartRate: 141.6, activeEnergy: 87.9, sentAt: t0).activeEnergyText == "87")
        #expect(LiveMetrics(heartRate: nil, activeEnergy: 0, sentAt: t0).heartRateText == "--")
    }

    @Test func firstIsSent() {
        #expect(MetricsThrottle.shouldSend(LiveMetrics(heartRate: 120, activeEnergy: 1, sentAt: t0), lastSent: nil))
    }

    @Test func changeYouCanSeeIsSent() {
        let last = LiveMetrics(heartRate: 120, activeEnergy: 10.2, sentAt: t0)
        #expect(MetricsThrottle.shouldSend(LiveMetrics(heartRate: 121, activeEnergy: 10.2, sentAt: at(0.5)), lastSent: last))
        #expect(MetricsThrottle.shouldSend(LiveMetrics(heartRate: 120, activeEnergy: 11.0, sentAt: at(0.5)), lastSent: last))
    }

    @Test func changeYouCannotSeeIsNotSent() {
        // The phone shows whole bpm and whole kcal.
        let last = LiveMetrics(heartRate: 120.2, activeEnergy: 10.2, sentAt: t0)
        #expect(!MetricsThrottle.shouldSend(LiveMetrics(heartRate: 120.4, activeEnergy: 10.4, sentAt: at(0.5)), lastSent: last))
    }
}

@Suite("Recording exercises as Health segments")
struct SegmentRecorderTests {
    private let squat = work(1, "Squat + Pulse", start: 15)
    private let knee = work(2, "Standing Knee + Toe Tap", start: 75)

    @Test func anExerciseBecomesOneSegment() {
        var r = SegmentRecorder()
        r.update(segment: squat, isPlaying: true, at: at(0))
        r.update(segment: squat, isPlaying: true, at: at(25))
        r.update(segment: rest(1, start: 65), isPlaying: true, at: at(50))
        #expect(r.completed == [RecordedSegment(name: "Squat + Pulse", exerciseNumber: 1, start: at(0), end: at(50))])
    }

    @Test func restsAndTheIntroAreNotRecorded() {
        var r = SegmentRecorder()
        r.update(segment: nil, isPlaying: true, at: at(0))                 // intro
        r.update(segment: rest(1, start: 65), isPlaying: true, at: at(5))
        r.finish(at: at(15))
        #expect(r.completed.isEmpty)
    }

    @Test func skippingCutsTheExerciseShort() {
        var r = SegmentRecorder()
        r.update(segment: squat, isPlaying: true, at: at(0))
        r.update(segment: knee, isPlaying: true, at: at(20))               // Skip straight to exercise 2
        r.finish(at: at(70))
        #expect(r.completed.map(\.name) == ["Squat + Pulse", "Standing Knee + Toe Tap"])
        #expect(r.completed[0].end == at(20))
        #expect(r.completed[1].start == at(20))
    }

    @Test func skippingThroughQuicklyLeavesNoBlips() {
        var r = SegmentRecorder()
        r.update(segment: squat, isPlaying: true, at: at(0))
        r.update(segment: knee, isPlaying: true, at: at(1))                // tapped Skip twice in a row
        r.update(segment: work(3, "Good Morning", start: 135), isPlaying: true, at: at(2))
        r.finish(at: at(40))
        #expect(r.completed.map(\.name) == ["Good Morning"])
    }

    @Test func pauseClosesTheSegmentAndResumeStartsANewOne() {
        var r = SegmentRecorder()
        r.update(segment: squat, isPlaying: true, at: at(0))
        r.update(segment: squat, isPlaying: false, at: at(20))
        r.update(segment: squat, isPlaying: true, at: at(80))              // paused for a minute
        r.finish(at: at(110))
        #expect(r.completed.map(\.start) == [at(0), at(80)])
        #expect(r.completed.map(\.end) == [at(20), at(110)])
    }

    @Test func restartingTheSameExerciseKeepsOneSegment() {
        // Back within an exercise restarts it; it's still the same exercise being done.
        var r = SegmentRecorder()
        r.update(segment: squat, isPlaying: true, at: at(0))
        r.update(segment: squat, isPlaying: true, at: at(30))
        r.finish(at: at(80))
        #expect(r.completed.count == 1)
    }

    @Test func finishClosesTheOpenSegmentOnce() {
        var r = SegmentRecorder()
        r.update(segment: squat, isPlaying: true, at: at(0))
        r.finish(at: at(30))
        r.finish(at: at(40))
        #expect(r.completed == [RecordedSegment(name: "Squat + Pulse", exerciseNumber: 1, start: at(0), end: at(30))])
    }

    @Test func newSegmentsAreHandedOutOnlyOnce() {
        var r = SegmentRecorder()
        r.update(segment: squat, isPlaying: true, at: at(0))
        r.update(segment: knee, isPlaying: true, at: at(50))
        #expect(r.takeNew().map(\.name) == ["Squat + Pulse"])
        #expect(r.takeNew().isEmpty)
        r.finish(at: at(100))
        #expect(r.takeNew().map(\.name) == ["Standing Knee + Toe Tap"])
    }
}
