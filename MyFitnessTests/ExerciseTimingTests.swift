import Foundation
import Testing

private final class ExerciseTimingToken {}
private let bundle = Bundle(for: ExerciseTimingToken.self)
private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

private func seg(_ name: String, _ n: Int, _ from: Double, _ to: Double) -> RecordedSegment {
    RecordedSegment(name: name, exerciseNumber: n, start: t0.addingTimeInterval(from), end: t0.addingTimeInterval(to))
}

@Suite("Exercise timing")
struct ExerciseTimingTests {
    private func timeline() throws -> WorkoutTimeline {
        try #require(WorkoutTimeline.bundled("cbKkB3POqaY", bundle: bundle))
    }

    /// Seconds per exercise, summed over a pause; planned length from the timeline.
    @Test func secondsAndPlannedLength() throws {
        let r = ExerciseResult.timed([seg("Squats", 3, 0, 15), seg("Squats", 3, 30, 50), seg("Superman", 16, 60, 70)],
                                     timeline: try timeline())
        #expect(r.map(\.exerciseNumber) == [3, 16])
        #expect(r[0].seconds == 35)
        #expect(r[0].plannedSeconds == 40)
        #expect(r[0].name == "Squats")
        #expect(r[1].seconds == 10)
    }

    @Test func heartRateResultsCarrySeconds() throws {
        var track = HeartRateTrack()
        track.add(120, at: t0.addingTimeInterval(5))
        let r = track.results(for: [seg("Squats", 3, 0, 40)], timeline: try timeline())
        #expect(r.first?.seconds == 40)
        #expect(r.first?.plannedSeconds == 40)
        #expect(r.first?.averageHeartRate == 120)
    }

    /// Phone and watch both time an exercise: the longer stands (the other may have joined late).
    @Test func mergeKeepsTheLongerTime() {
        let phone = ExerciseResult(name: "Squats", exerciseNumber: 3, seconds: 38, plannedSeconds: 40)
        let watch = ExerciseResult(name: "Squats", exerciseNumber: 3, averageHeartRate: 130, seconds: 20)
        let m = phone.merging(watch)
        #expect(m.seconds == 38)
        #expect(m.plannedSeconds == 40)
        #expect(m.averageHeartRate == 130)
        #expect(watch.merging(phone).seconds == 38)
    }

    /// Records saved before 10 Dec 2026 have no times.
    @Test func oldRecordsDecodeWithoutTimes() throws {
        let json = #"{"name":"Squats","exerciseNumber":3,"averageHeartRate":120}"#
        let r = try JSONDecoder().decode(ExerciseResult.self, from: Data(json.utf8))
        #expect(r.seconds == nil)
        #expect(r.plannedSeconds == nil)
    }

    /// What the muscle map reads from a record.
    @Test func muscleSessionUsesTheRecordedTimes() throws {
        let t = try timeline()
        var record = WorkoutRecord(id: UUID(), kind: .video, videoID: t.videoID, title: "", start: t0, duration: 600,
                                   exercisesDone: 1, exerciseCount: 37, activeEnergy: nil, averageHeartRate: nil, dumbbellKg: nil)
        record.exercises = ExerciseResult.timed([seg("Squats", 3, 0, 40)], timeline: t)
        let s = try #require(MuscleSession(record: record, timeline: t))
        #expect(!s.estimated)
        #expect(s.exercises == [MuscleExerciseDone(name: "Squats", seconds: 40, plannedSeconds: 40)])
    }

    /// Back from a locked phone 10 minutes later: an exercise never counts for more than its length.
    @Test func timeIsCappedAtThePlannedLength() throws {
        let r = ExerciseResult.timed([seg("Squats", 3, 0, 610)], timeline: try timeline())
        #expect(r.first?.seconds == 40)
    }

    /// Weights are saved only for exercises done by the half rule (or with heart rate from the watch).
    @Test func weightsAreSavedOnlyForExercisesDone() {
        let list = [ExerciseResult(name: "A", exerciseNumber: 1, kg: 5), ExerciseResult(name: "B", exerciseNumber: 2, kg: 5),
                    ExerciseResult(name: "C", exerciseNumber: 3, kg: 5)]
        let done = [ExerciseResult(name: "A", exerciseNumber: 1, seconds: 38, plannedSeconds: 40),
                    ExerciseResult(name: "B", exerciseNumber: 2, seconds: 4, plannedSeconds: 40),
                    ExerciseResult(name: "C", exerciseNumber: 3, averageHeartRate: 120)]
        #expect(ExerciseWeights.toSave(list, done: done).map(\.exerciseNumber) == [1, 3])
    }

    /// A deleted workout keeps its weeks on the map: recorded times don't need the timeline.
    @Test func muscleSessionWithoutTheTimeline() throws {
        var record = WorkoutRecord(id: UUID(), kind: .video, videoID: "gone", title: "", start: t0, duration: 600,
                                   exercisesDone: 1, exerciseCount: 10, activeEnergy: nil, averageHeartRate: nil, dumbbellKg: nil)
        record.exercises = [ExerciseResult(name: "Squats", exerciseNumber: 1, seconds: 40, plannedSeconds: 40)]
        let s = try #require(MuscleSession(record: record, timeline: nil))
        #expect(s.exercises.count == 1)
    }

    /// Without a planned length a recorded exercise can't be held to the half rule, so it isn't counted,
    /// the same as `exercisesDone`.
    @Test func recordedWithoutAPlannedLengthIsLeftOut() throws {
        let s = try #require(MuscleSession(record: WorkoutRecord(id: UUID(), kind: .video, videoID: nil, title: "", start: t0,
                                                                 duration: 60, exercisesDone: 1, exerciseCount: 2, activeEnergy: nil,
                                                                 averageHeartRate: nil, dumbbellKg: nil),
                                           timeline: nil,
                                           recorded: [MuscleExerciseDone(name: "Squats", seconds: 4, plannedSeconds: nil),
                                                      MuscleExerciseDone(name: "Superman", seconds: 30, plannedSeconds: 30)]))
        #expect(s.exercises.map(\.name) == ["Superman"])
    }
}
