import Foundation
import Testing

private let day = Date(timeIntervalSince1970: 1_796_380_000)   // 4 Dec 2026, 10:26 UTC

private func record(_ id: UUID = UUID(), start: Date = day, title: String = "Standing HIIT with dumbbells",
                    videoID: String? = "WxAkMuXERBE", kind: WorkoutRecord.Kind = .video,
                    duration: TimeInterval = 1800, done: Int? = 30, total: Int? = 36,
                    kcal: Double? = nil, hr: Double? = nil, kg: Double? = nil) -> WorkoutRecord {
    WorkoutRecord(id: id, kind: kind, videoID: videoID, title: title, start: start, duration: duration,
                  exercisesDone: done, exerciseCount: total, activeEnergy: kcal, averageHeartRate: hr, dumbbellKg: kg)
}

private func tempLog() -> WorkoutLog {
    WorkoutLog(fileURL: FileManager.default.temporaryDirectory.appendingPathComponent("log-\(UUID().uuidString).json"))
}

@Suite("Workout record")
struct WorkoutRecordTests {
    @Test func watchNumbersFillInThePhonesRecord() {
        let id = UUID()
        let phone = record(id, done: 30)
        let watch = record(id, duration: 1790, done: nil, total: nil, kcal: 312, hr: 151)
        let merged = phone.merging(watch)
        #expect(merged.activeEnergy == 312)
        #expect(merged.averageHeartRate == 151)
        #expect(merged.exercisesDone == 30)        // not wiped by the watch's nil
        #expect(merged.duration == 1790)
    }

    @Test func weightSetLaterIsKept() {
        let id = UUID()
        let merged = record(id, kg: 4).merging(record(id, kcal: 300))
        #expect(merged.dumbbellKg == 4)
    }

    @Test func roundTripsThroughUserInfo() throws {
        let r = record(kcal: 300, hr: 150, kg: 4.5)
        #expect(try #require(WorkoutRecord(userInfo: r.userInfo)) == r)
        #expect(WorkoutRecord(userInfo: ["command": "skip"]) == nil)
    }

    @Test func aQuickPeekIsNotLogged() {
        #expect(!record(duration: 40, done: 0).isWorthKeeping)
        #expect(record(duration: 40, done: 1).isWorthKeeping)
        #expect(record(kind: .walk, duration: 600, done: nil).isWorthKeeping)
        #expect(!record(kind: .walk, duration: 30, done: nil).isWorthKeeping)
    }
}

@Suite("Workout log")
struct WorkoutLogTests {
    @Test func upsertAddsThenMerges() {
        let log = tempLog()
        let id = UUID()
        log.upsert(record(id))
        log.upsert(record(id, done: nil, kcal: 280))
        #expect(log.records.count == 1)
        #expect(log.records[0].activeEnergy == 280)
        #expect(log.records[0].exercisesDone == 30)
    }

    @Test func keepsNewestFirstAndSurvivesARestart() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("log-\(UUID().uuidString).json")
        let log = WorkoutLog(fileURL: url)
        log.upsert(record(start: day))
        log.upsert(record(start: day.addingTimeInterval(-86_400), title: "Bodyweight HIIT"))
        let reopened = WorkoutLog(fileURL: url)
        #expect(reopened.records.map(\.title) == ["Standing HIIT with dumbbells", "Bodyweight HIIT"])
    }

    @Test func findsTheWorkoutsOfADay() {
        let log = tempLog()
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        log.upsert(record(start: day))
        log.upsert(record(start: day.addingTimeInterval(-86_400)))
        #expect(log.records(on: day, calendar: cal).count == 1)
    }

    @Test func deleteRemoves() {
        let log = tempLog()
        let r = record()
        log.upsert(r)
        log.delete(r.id)
        #expect(log.records.isEmpty)
    }

    @Test func settingTheWeightKeepsWhatTheWatchSentMeanwhile() {
        let log = tempLog()
        let id = UUID()
        log.upsert(record(id))
        log.upsert(record(id, duration: 1790, done: nil, kcal: 300))    // arrives while the summary is open
        log.setDumbbellKg(4.5, for: id)
        #expect(log.records[0].dumbbellKg == 4.5)
        #expect(log.records[0].activeEnergy == 300)
        #expect(log.records[0].duration == 1790)
        log.setDumbbellKg(nil, for: id)
        #expect(log.records[0].dumbbellKg == nil)
    }

    @Test func lastWeightIsTheMostRecentForThatVideo() {
        let log = tempLog()
        log.upsert(record(start: day.addingTimeInterval(-86_400 * 2), kg: 3))
        log.upsert(record(start: day.addingTimeInterval(-86_400), kg: 4))
        log.upsert(record(start: day, kg: nil))
        log.upsert(record(start: day, videoID: "cbKkB3POqaY", kg: 9))
        #expect(log.lastDumbbellKg(videoID: "WxAkMuXERBE") == 4)
        #expect(log.lastDumbbellKg(videoID: "nope") == nil)
    }
}

@Suite("CSV export")
struct CSVTests {
    @Test func hasAHeaderAndOneRowPerWorkout() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        let csv = WorkoutLog.csv([record(kcal: 312.4, hr: 150.6, kg: 4)], calendar: cal)
        let lines = csv.split(separator: "\n").map(String.init)
        #expect(lines[0] == "Date,Time,Workout,Kind,Minutes,Exercises,Active kcal,Avg heart rate,Dumbbells (kg)")
        #expect(lines[1] == "2026-12-04,10:26,Standing HIIT with dumbbells,video,30,30/36,312,151,4")
    }

    @Test func quotesTextWithCommasOrQuotes() {
        let csv = WorkoutLog.csv([record(title: #"Walk, "easy""#, kind: .walk, done: nil, total: nil)])
        #expect(csv.contains(#""Walk, ""easy""""#))
    }
}

@Suite("Dumbbell weight")
struct DumbbellWeightTests {
    @Test func stepsByHalfAKiloWithinRange() {
        #expect(DumbbellWeight.clamped(4.26) == 4.5)
        #expect(DumbbellWeight.clamped(-1) == 0)
        #expect(DumbbellWeight.clamped(99) == DumbbellWeight.maximum)
    }

    @Test func formatsWithoutNeedlessDecimals() {
        #expect(DumbbellWeight.text(4) == "4 kg")
        #expect(DumbbellWeight.text(4.5) == "4.5 kg")
    }
}

private final class Token {}
private func dumbbellTimeline() throws -> WorkoutTimeline {
    try #require(WorkoutTimeline.bundled("WxAkMuXERBE", bundle: Bundle(for: Token.self)))
}
private let t0 = Date(timeIntervalSinceReferenceDate: 9_000)
private func done(_ n: Int, _ seconds: Double, at offset: Double = 0) -> RecordedSegment {
    RecordedSegment(name: "Ex \(n)", exerciseNumber: n, start: t0.addingTimeInterval(offset),
                    end: t0.addingTimeInterval(offset + seconds))
}

@Suite("Building a workout record from what was done")
struct RecordBuildingTests {
    @Test func anExerciseCountsOnceDoneForHalfItsLength() throws {
        let t = try dumbbellTimeline()                       // 50 s exercises
        #expect(t.exercisesDone([done(1, 50), done(2, 24), done(3, 25)]) == 2)
    }

    @Test func piecesOfOneExerciseAddUp() throws {
        // Paused half way through: two segments for the same exercise.
        let t = try dumbbellTimeline()
        #expect(t.exercisesDone([done(1, 15), done(1, 15, at: 60)]) == 1)
        #expect(t.exercisesDone([done(1, 50), done(1, 50, at: 60)]) == 1)
    }

    @Test func videoRecordCarriesTheWorkoutsDetails() throws {
        let t = try dumbbellTimeline()
        let id = UUID()
        let r = WorkoutRecord.video(id: id, timeline: t, start: t0, end: t0.addingTimeInterval(600),
                                    segments: [done(1, 50), done(2, 50, at: 60)])
        #expect(r.id == id)
        #expect(r.kind == .video)
        #expect(r.videoID == "WxAkMuXERBE")
        #expect(r.title == t.title)
        #expect(r.duration == 600)
        #expect(r.exercisesDone == 2)
        #expect(r.exerciseCount == t.exerciseCount)
        #expect(r.dumbbellKg == nil)
    }
}
