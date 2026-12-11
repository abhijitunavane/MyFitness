import Foundation
import Testing

private final class MuscleReportToken {}
private let bundle = Bundle(for: MuscleReportToken.self)

private var calendar: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "Asia/Kolkata")!
    return c
}()

private func date(_ d: Int, _ h: Int = 7) -> Date {
    calendar.date(from: DateComponents(year: 2026, month: 12, day: d, hour: h))!
}

private func record(_ day: Int, _ exercises: [(String, Double, Double)], video: String? = "cbKkB3POqaY",
                    kind: WorkoutRecord.Kind = .video) -> WorkoutRecord {
    var r = WorkoutRecord(id: UUID(), kind: kind, videoID: video, title: "", start: date(day), duration: 1600,
                          exercisesDone: exercises.count, exerciseCount: 37, activeEnergy: nil, averageHeartRate: nil,
                          dumbbellKg: nil)
    r.exercises = exercises.enumerated().map { i, e in
        ExerciseResult(name: e.0, exerciseNumber: i + 1, seconds: e.1, plannedSeconds: e.2)
    }
    return r
}

private struct Fixture {
    let resolver: MuscleResolver
    let levels: MuscleLevels
    let timelines: [String: WorkoutTimeline]

    init() throws {
        resolver = MuscleResolver(table: try #require(MuscleTable.bundled(bundle: bundle)))
        let a = try #require(WorkoutTimeline.bundled("cbKkB3POqaY", bundle: bundle))
        let b = try #require(WorkoutTimeline.bundled("WxAkMuXERBE", bundle: bundle))
        levels = MuscleLevels(reference: MuscleVolume.reference(bodyweight: a, weights: b, resolver: resolver))
        timelines = [a.videoID: a, b.videoID: b]
    }

    func report(_ records: [WorkoutRecord], _ period: MuscleReport.Period, now: Date = date(10, 20),
                skipped: [String: Set<Int>] = [:]) -> MuscleReport {
        MuscleReport(records: records, period: period, now: now, calendar: calendar, timeline: { timelines[$0] },
                     skipped: { skipped[$0] ?? [] }, resolver: resolver, levels: levels)
    }
}

@Suite("Muscle report")
struct MuscleReportTests {
    @Test func periods() {
        let now = date(10, 20)    // Thursday
        #expect(MuscleReport.Period.thisWeek.interval(now: now, calendar: calendar).start == calendar.startOfDay(for: date(7)))
        #expect(MuscleReport.Period.last7Days.interval(now: now, calendar: calendar).start == calendar.startOfDay(for: date(4)))
        // This week and the three before: from Monday 16 Nov.
        let four = MuscleReport.Period.fourWeeks.interval(now: now, calendar: calendar)
        #expect(four.start == calendar.date(from: DateComponents(year: 2026, month: 11, day: 16)))
        #expect(four.end == calendar.startOfDay(for: date(14)))
        #expect(MuscleReport.Period.fourWeeks.weeks == 4)
        #expect(MuscleReport.Period.thisWeek.weeks == 1)
    }

    @Test func trainedCountRankingAndUntrained() throws {
        let f = try Fixture()
        let r = f.report([record(8, [("Squats", 40, 40), ("Push Ups", 40, 40), ("Moonwalk", 120, 120)])], .thisWeek)
        #expect(r.trainedCount == r.rows.count)
        #expect(r.rows.first?.minutes == r.rows.map(\.minutes).max())
        #expect(r.rows.allSatisfy { $0.minutes > 0 })
        #expect(zip(r.rows, r.rows.dropFirst()).allSatisfy { $0.minutes >= $1.minutes })
        #expect(r.untrained.contains(.calves))
        #expect(r.unmappedSeconds == 120)
        #expect(r.unmappedNames == ["Moonwalk"])
        #expect(r.levels[.quads] ?? 0 >= 1)
        #expect(r.levels[.calves] == 0)
    }

    @Test func tappedMuscleLine() throws {
        let f = try Fixture()
        let r = f.report([record(8, [("Squats", 40, 40), ("Squats", 40, 40)])], .thisWeek)
        let quads = try #require(r.rows.first { $0.muscle == .quads })
        let minutes = max(1, Int(quads.minutes.rounded()))
        let sets = Int(quads.sets.rounded())
        #expect(r.line(for: .quads) == "Quads: \(minutes) min · \(sets) \(sets == 1 ? "set" : "sets")")
        #expect(sets == 2)
        #expect(r.line(for: .calves) == "Calves: not trained yet")
        let one = f.report([record(8, [("Squats", 40, 40)])], .thisWeek)
        #expect(one.line(for: .quads).hasSuffix("· 1 set"))
    }

    @Test func walksAndOtherWeeksAreLeftOut() throws {
        let f = try Fixture()
        let r = f.report([record(6, [("Squats", 40, 40)]), record(8, [], video: nil, kind: .walk)], .thisWeek)
        #expect(r.trainedCount == 0)
        #expect(r.isEmpty)
    }

    /// Four weeks are judged against four plan weeks: one squat set doesn't light the map up.
    @Test func fourWeeksScaleTheLevels() throws {
        let f = try Fixture()
        let records = (0..<5).map { record(7 + $0, Array(repeating: ("Squats", 40.0, 40.0), count: 10)) }
        let week = f.report(records, .thisWeek, now: date(11, 20))
        let month = f.report(records, .fourWeeks, now: date(11, 20))
        #expect((week.levels[.quads] ?? 0) > (month.levels[.quads] ?? 0))
    }

    /// Records outside the period aren't even looked at (the log grows; the period doesn't).
    @Test func onlyRecordsInThePeriodAreRead() throws {
        let f = try Fixture()
        var looked = 0
        let old = (0..<50).map { _ in record(1, [("Squats", 40, 40)]) }
        _ = MuscleReport(records: old + [record(8, [("Squats", 40, 40)])], period: .thisWeek, now: date(10, 20), calendar: calendar,
                         timeline: { looked += 1; return f.timelines[$0] }, skipped: { _ in [] }, resolver: f.resolver, levels: f.levels)
        #expect(looked == 1)
    }

    @Test func estimatedWeeksAreMarked() throws {
        let f = try Fixture()
        var old = WorkoutRecord(id: UUID(), kind: .video, videoID: "cbKkB3POqaY", title: "", start: date(8), duration: 1600,
                                exercisesDone: 37, exerciseCount: 37, activeEnergy: nil, averageHeartRate: nil, dumbbellKg: nil)
        old.exercises = nil
        let r = f.report([old], .thisWeek)
        #expect(r.estimated)
        #expect(r.trainedCount > 10)
    }
}

@Suite("Today's muscles")
struct WorkoutMusclesTests {
    @Test func mostNewAndStillToDo() throws {
        let f = try Fixture()
        let monday = record(7, [("Push Ups", 40, 40)])
        let today = record(9, [("Squats", 40, 40), ("Superman", 40, 40), ("Crunches", 30, 30)])
        let s = try #require(WorkoutMuscles(record: today, allRecords: [monday, today], calendar: calendar,
                                            timeline: { f.timelines[$0] }, skipped: { _ in [] },
                                            resolver: f.resolver, levels: f.levels))
        #expect(s.most.count <= 3)
        #expect(s.most.first == .quads || s.most.first == .glutes || s.most.first == .lowerBack)
        #expect(s.newThisWeek.contains(.quads))
        #expect(!s.newThisWeek.contains(.chest), "chest was trained Monday")
        #expect(s.weekTrained >= s.newThisWeek.count)
        #expect(s.stillToDo.contains(.calves))
        #expect(!s.stillToDo.contains(.quads))
        #expect(s.levels[.quads] ?? 0 > 0)
    }

    @Test func aWalkHasNoMuscles() throws {
        let f = try Fixture()
        let walk = record(9, [], video: nil, kind: .walk)
        #expect(WorkoutMuscles(record: walk, allRecords: [walk], calendar: calendar, timeline: { f.timelines[$0] },
                               skipped: { _ in [] }, resolver: f.resolver, levels: f.levels) == nil)
    }

    /// "Most: quads, glutes, abs."
    @Test func sentence() {
        #expect(WorkoutMuscles.list([.quads, .glutes, .abs]) == "quads, glutes, abs")
        #expect(WorkoutMuscles.list([.upperBack]) == "upper back")
    }
}

@Suite("Half-length rule")
struct HalfLengthRuleTests {
    @Test func oneRuleEverywhere() {
        #expect(ExerciseResult.isDone(seconds: 20, planned: 40))
        #expect(!ExerciseResult.isDone(seconds: 19.9, planned: 40))
        #expect(!ExerciseResult.isDone(seconds: 40, planned: nil))
        #expect(!ExerciseResult.isDone(seconds: 0, planned: 0))
    }

    /// `exercisesDone` and the times saved agree: two pieces of one exercise sum.
    @Test func exercisesDoneAgreesWithTheTimes() throws {
        let t = try #require(WorkoutTimeline.bundled("cbKkB3POqaY", bundle: bundle))
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        let segs = [RecordedSegment(name: "Squats", exerciseNumber: 3, start: t0, end: t0.addingTimeInterval(12)),
                    RecordedSegment(name: "Squats", exerciseNumber: 3, start: t0.addingTimeInterval(20), end: t0.addingTimeInterval(30)),
                    RecordedSegment(name: "Superman", exerciseNumber: 16, start: t0, end: t0.addingTimeInterval(10))]
        let timed = ExerciseResult.timed(segs, timeline: t)
        #expect(t.exercisesDone(segs) == timed.filter { ExerciseResult.isDone(seconds: $0.seconds ?? 0, planned: $0.plannedSeconds) }.count)
        #expect(t.exercisesDone(segs) == 1)
    }

    /// A zero-length exercise (from the editor or an import) is never done.
    @Test func zeroLengthIsNeverDone() {
        let t = WorkoutTimeline(videoID: "z", title: "", videoLength: 100, firstExerciseStart: 0, usesDumbbells: false,
                                blocks: [.init(name: "A", work: 0, rest: 10, exercises: ["Squats"])])
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(t.exercisesDone([RecordedSegment(name: "Squats", exerciseNumber: 1, start: t0, end: t0.addingTimeInterval(5))]) == 0)
    }
}

@Suite("Skip lists, read only")
struct SkipPeekTests {
    @Test func peekReadsWithoutCaching() {
        let defaults = UserDefaults(suiteName: "peek-\(UUID())")!
        let store = SkipStore(defaults: defaults)
        store.add(3, videoID: "v")
        #expect(store.peek("v") == [3])
        let other = SkipStore(defaults: defaults)
        #expect(other.peek("v") == [3], "read from disk")
        #expect(other.peek("none") == [])
    }
}
