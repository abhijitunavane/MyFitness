import Foundation
import Testing

private final class Token {}
private let day = Date(timeIntervalSince1970: 1_796_380_000)

private func record(start: Date = day, kg: Double? = nil, _ ex: [ExerciseResult]? = nil) -> WorkoutRecord {
    var r = WorkoutRecord(id: UUID(), kind: .video, videoID: "WxAkMuXERBE", title: "Standing HIIT", start: start,
                          duration: 1800, exercisesDone: 30, exerciseCount: 36, activeEnergy: nil, averageHeartRate: nil,
                          dumbbellKg: kg)
    r.exercises = ex
    return r
}
private func tempLog() -> WorkoutLog {
    WorkoutLog(fileURL: FileManager.default.temporaryDirectory.appendingPathComponent("log-\(UUID().uuidString).json"))
}

@Suite("Dumbbell weight per exercise")
struct ExerciseWeightTests {
    private func timeline() throws -> WorkoutTimeline {
        try #require(WorkoutTimeline.bundled("WxAkMuXERBE", bundle: Bundle(for: Token.self)))
    }

    private let any = DumbbellSet(owned: [], adjustable: true)

    @Test func listsTheWorkoutsExercisesNotTheCoolDown() throws {
        let list = ExerciseWeights.initial(try timeline(), planKg: 5, dumbbells: any)
        #expect(list.count == 30)
        #expect(list.first == ExerciseResult(name: "Squat + Pulse", exerciseNumber: 1, kg: 5))
        #expect(!list.contains { $0.name.contains("Stretch") })
    }

    @Test func fillsInEachExercisesOwnWeight() throws {
        var t = try timeline()
        t.exerciseKg = [1: 6, 4: 0]
        let list = ExerciseWeights.initial(t, planKg: 5, dumbbells: any)
        #expect(list[0].kg == 6)
        #expect(list[3].kg == 0)             // Front Kicks: no weight
        #expect(list[1].kg == 5)
    }

    @Test func leavesOutAlwaysSkippedExercises() throws {
        let list = ExerciseWeights.initial(try timeline(), planKg: 5, dumbbells: any, skipping: [2, 3])
        #expect(list.count == 28)
        #expect(!list.contains { $0.exerciseNumber == 2 })
    }

    @Test func sameForAllLeavesNoWeightExercisesAlone() {
        let list = [ExerciseResult(name: "A", exerciseNumber: 1, kg: 4), ExerciseResult(name: "Kicks", exerciseNumber: 2, kg: 0)]
        let set = ExerciseWeights.setAll(list, to: 6, keepingAtZero: [2])
        #expect(set.map(\.kg) == [6, 0])
        let down = ExerciseWeights.setAll(set, to: 0, keepingAtZero: [2])
        #expect(ExerciseWeights.setAll(down, to: 3, keepingAtZero: [2]).map(\.kg) == [3, 0])   // back up from 0
    }

    @Test func onlyTheExercisesDoneAreSavedWhenTheWatchSaidWhich() {
        let list = [1, 2, 3].map { ExerciseResult(name: "\($0)", exerciseNumber: $0, kg: 5) }
        let done = [ExerciseResult(name: "1", exerciseNumber: 1, averageHeartRate: 140, peakHeartRate: 150),
                    ExerciseResult(name: "3", exerciseNumber: 3, averageHeartRate: 140, peakHeartRate: 150)]
        #expect(ExerciseWeights.toSave(list, done: done).map(\.exerciseNumber) == [1, 3])
        #expect(ExerciseWeights.toSave(list, done: nil).count == 3)
    }

    @Test func lastTimeIsTheNewestWeightForEachExercise() {
        let log = tempLog()
        log.upsert(record(start: day, [ExerciseResult(name: "A", exerciseNumber: 1, kg: 4), ExerciseResult(name: "B", exerciseNumber: 2, kg: 3)]))
        log.upsert(record(start: day.addingTimeInterval(86_400), [ExerciseResult(name: "A", exerciseNumber: 1, kg: 5),
                                                                  ExerciseResult(name: "B", exerciseNumber: 2, averageHeartRate: 150)]))
        #expect(log.lastExerciseKg(videoID: "WxAkMuXERBE") == [1: 5, 2: 3])
        #expect(log.lastExerciseKg(videoID: "other").isEmpty)
    }

    @Test func savingWeightsKeepsTheWatchsHeartRate() {
        let log = tempLog()
        let r = record([ExerciseResult(name: "A", exerciseNumber: 1, averageHeartRate: 140, peakHeartRate: 150)])
        log.upsert(r)
        log.setExerciseWeights([ExerciseResult(name: "A", exerciseNumber: 1, kg: 6)], for: r.id)
        #expect(log.record(r.id)?.exercises == [ExerciseResult(name: "A", exerciseNumber: 1, averageHeartRate: 140, peakHeartRate: 150, kg: 6)])
    }

    @Test func theWorkoutsWeightIsTheOneUsedMost() {
        let list = [4.0, 5, 5, 0, 6].enumerated().map { ExerciseResult(name: "\($0.offset)", exerciseNumber: $0.offset + 1, kg: $0.element) }
        #expect(ExerciseWeights.mostUsed(list) == 5)
        #expect(ExerciseWeights.mostUsed([ExerciseResult(name: "x", exerciseNumber: 1, kg: 0)]) == nil)
    }
}

@Suite("Phase records")
struct PhaseRecordTests {
    private var cal: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Kolkata")!
        return c
    }
    private func date(_ y: Int, _ m: Int, _ d: Int) -> Date { cal.date(from: DateComponents(year: y, month: m, day: d, hour: 9))! }
    private var program: Program { Program(start: date(2026, 11, 30), calendar: cal) }

    @Test func aWeightAboveThePhaseTopIsARecord() {
        #expect(program.phaseTopKg(on: date(2026, 12, 10)) == 4)     // month 1: 2-4 kg
        #expect(program.phaseTopKg(on: date(2027, 1, 10)) == 5)      // months 2-3
        #expect(program.phaseTopKg(on: date(2027, 4, 10)) == 8)      // months 4-6
        #expect(program.isAbovePhase(6, on: date(2027, 1, 10)))
        #expect(!program.isAbovePhase(5, on: date(2027, 1, 10)))
    }

    @Test func aNewPRIsAboveThePhaseAndHeavierThanEverBefore() {
        let history = [record(start: day, [ExerciseResult(name: "Goblet", exerciseNumber: 21, kg: 6)])]
        let jan = date(2027, 1, 10)                                     // phase top 5 kg
        #expect(!Insights.isNewPR(kg: 6, exercise: "Goblet", on: jan, history: history, program: program))   // done before
        #expect(Insights.isNewPR(kg: 6.5, exercise: "Goblet", on: jan, history: history, program: program))
        #expect(Insights.isNewPR(kg: 6, exercise: "Arnold", on: jan, history: history, program: program))
        #expect(!Insights.isNewPR(kg: 5, exercise: "Arnold", on: jan, history: history, program: program))  // within the phase
    }

    @Test func heaviestPerExerciseAcrossWorkouts() {
        let records = [
            record(start: day, [ExerciseResult(name: "Goblet Squat + Pulse", exerciseNumber: 21, kg: 5),
                                ExerciseResult(name: "Arnold Press", exerciseNumber: 28, kg: 4)]),
            record(start: day.addingTimeInterval(86_400), [ExerciseResult(name: "Goblet Squat + Pulse", exerciseNumber: 21, kg: 6),
                                                           ExerciseResult(name: "Front Kicks", exerciseNumber: 4, kg: 0)]),
        ]
        let heaviest = Insights.heaviestPerExercise(records)
        #expect(heaviest.map(\.name) == ["Goblet Squat + Pulse", "Arnold Press"])
        #expect(heaviest.first?.kg == 6)
        #expect(heaviest.first?.date == day.addingTimeInterval(86_400))
    }
}
