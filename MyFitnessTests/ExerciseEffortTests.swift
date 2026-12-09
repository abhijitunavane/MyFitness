import Foundation
import Testing

private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
private func at(_ s: TimeInterval) -> Date { t0.addingTimeInterval(s) }
private func seg(_ name: String, _ n: Int, _ a: TimeInterval, _ b: TimeInterval) -> RecordedSegment {
    RecordedSegment(name: name, exerciseNumber: n, start: at(a), end: at(b))
}

@Suite("Heart rate per exercise")
struct ExerciseHeartRateTests {
    @Test func averageAndPeakWhileEachExerciseWasOn() {
        var track = HeartRateTrack()
        for (s, bpm) in [(5.0, 120.0), (15, 140), (25, 150), (45, 130), (55, 160), (65, 170), (95, 110)] { track.add(bpm, at: at(s)) }
        let results = track.results(for: [seg("Squats", 1, 10, 40), seg("Lunges", 2, 50, 70)])
        #expect(results == [
            ExerciseResult(name: "Squats", exerciseNumber: 1, averageHeartRate: 140, peakHeartRate: 150),   // 130 at 45 s is within the lag
            ExerciseResult(name: "Lunges", exerciseNumber: 2, averageHeartRate: 165, peakHeartRate: 170),
        ])
    }

    @Test func heartRateCatchesUpAFewSecondsAfterTheExercise() {
        var track = HeartRateTrack()
        track.add(130, at: at(20))
        track.add(158, at: at(43))          // 3 s after it ended: still counts
        track.add(100, at: at(50))
        let r = track.results(for: [seg("Burpees", 1, 10, 40)])
        #expect(r.first?.peakHeartRate == 158)
    }

    @Test func aPausedExerciseInTwoPiecesIsOneResult() {
        var track = HeartRateTrack()
        track.add(140, at: at(15)); track.add(150, at: at(55))
        let r = track.results(for: [seg("Plank", 3, 10, 20), seg("Plank", 3, 50, 60)])
        #expect(r == [ExerciseResult(name: "Plank", exerciseNumber: 3, averageHeartRate: 145, peakHeartRate: 150)])
    }

    @Test func exercisesWithoutSamplesAreLeftOut() {
        var track = HeartRateTrack()
        track.add(140, at: at(15))
        #expect(track.results(for: [seg("A", 1, 10, 20), seg("B", 2, 100, 110)]).map(\.exerciseNumber) == [1])
    }

    @Test func hardestMovesArePeakFirst() {
        var r = WorkoutRecord(id: UUID(), kind: .video, videoID: "v", title: "T", start: t0, duration: 600,
                              exercisesDone: 3, exerciseCount: 3, activeEnergy: nil, averageHeartRate: nil, dumbbellKg: nil)
        r.exercises = [
            ExerciseResult(name: "A", exerciseNumber: 1, averageHeartRate: 140, peakHeartRate: 150),
            ExerciseResult(name: "B", exerciseNumber: 2, averageHeartRate: 150, peakHeartRate: 170),
            ExerciseResult(name: "C", exerciseNumber: 3, averageHeartRate: 155, peakHeartRate: 160),
            ExerciseResult(name: "D", exerciseNumber: 4, kg: 5),
        ]
        #expect(r.hardestMoves(limit: 2).map(\.name) == ["B", "C"])
    }
}

@Suite("Per-exercise results merge")
struct ExerciseMergeTests {
    private func record(_ exercises: [ExerciseResult]?) -> WorkoutRecord {
        var r = WorkoutRecord(id: UUID(), kind: .video, videoID: "v", title: "T", start: t0, duration: 600,
                              exercisesDone: 2, exerciseCount: 2, activeEnergy: nil, averageHeartRate: nil, dumbbellKg: nil)
        r.exercises = exercises
        return r
    }

    @Test func theWatchsHeartRateAndThePhonesWeightsCombine() {
        let watch = record([ExerciseResult(name: "A", exerciseNumber: 1, averageHeartRate: 140, peakHeartRate: 150)])
        let phone = record([ExerciseResult(name: "A", exerciseNumber: 1, kg: 5), ExerciseResult(name: "B", exerciseNumber: 2, kg: 4)])
        let merged = phone.merging(watch)
        #expect(merged.exercises == [
            ExerciseResult(name: "A", exerciseNumber: 1, averageHeartRate: 140, peakHeartRate: 150, kg: 5),
            ExerciseResult(name: "B", exerciseNumber: 2, kg: 4),
        ])
        #expect(watch.merging(phone).exercises == merged.exercises)
        #expect(phone.merging(record(nil)).exercises == phone.exercises)
    }

    @Test func oldRecordsWithoutExercisesStillDecode() throws {
        let old = #"{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","kind":"video","title":"T","start":0,"duration":60}"#
        let r = try JSONDecoder().decode(WorkoutRecord.self, from: Data(old.utf8))
        #expect(r.exercises == nil)
    }
}

@Suite("Hardest moves over weeks")
struct HardestMovesTrendTests {
    private func record(daysAgo: Double, _ ex: [(String, Double, Double)]) -> WorkoutRecord {
        var r = WorkoutRecord(id: UUID(), kind: .video, videoID: "v", title: "T", start: t0.addingTimeInterval(-daysAgo * 86_400),
                              duration: 600, exercisesDone: 1, exerciseCount: 1, activeEnergy: nil, averageHeartRate: nil, dumbbellKg: nil)
        r.exercises = ex.enumerated().map { ExerciseResult(name: $0.element.0, exerciseNumber: $0.offset + 1,
                                                           averageHeartRate: $0.element.1, peakHeartRate: $0.element.2) }
        return r
    }

    @Test func averagesEachExerciseOverTheLastFourWeeksPeakFirst() {
        let records = [
            record(daysAgo: 2, [("Burpees", 160, 176), ("Squats", 140, 150)]),
            record(daysAgo: 9, [("Burpees", 150, 170), ("Thrusters", 158, 172)]),
            record(daysAgo: 40, [("Squats", 170, 190)]),                    // older than 4 weeks
        ]
        let moves = Insights.hardestMoves(records, now: t0, limit: 3)
        #expect(moves.map(\.name) == ["Burpees", "Thrusters", "Squats"])
        #expect(moves.first == Insights.Move(name: "Burpees", averageHeartRate: 155, peakHeartRate: 173, times: 2))
    }
}
