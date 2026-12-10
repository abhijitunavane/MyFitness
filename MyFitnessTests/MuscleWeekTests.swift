import Foundation
import Testing

private final class MuscleWeekToken {}
private let bundle = Bundle(for: MuscleWeekToken.self)

private func resolver() throws -> MuscleResolver {
    MuscleResolver(table: try #require(MuscleTable.bundled(bundle: bundle)))
}

private var calendar: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "Asia/Kolkata")!
    return c
}()

private func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 9) -> Date {
    calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h))!
}

private func done(_ name: String, _ seconds: Double, of planned: Double? = 40) -> MuscleExerciseDone {
    MuscleExerciseDone(name: name, seconds: seconds, plannedSeconds: planned)
}

private func session(_ exercises: [MuscleExerciseDone], on day: Date = date(2026, 12, 8)) -> MuscleSession {
    MuscleSession(start: day, exercises: exercises)
}

private func close(_ a: Double?, _ b: Double) -> Bool { abs((a ?? -1) - b) < 0.0001 }

@Suite("Muscle volume")
struct MuscleVolumeTests {
    @Test func minutesTimesWeight() throws {
        let v = MuscleVolume(sessions: [session([done("Squats", 40)])], resolver: try resolver())
        #expect(close(v.load[.quads], 40.0 / 60))
        #expect(close(v.load[.glutes], 40.0 / 60))
        #expect(close(v.load[.hamstrings], 40.0 / 60 / 4))
        #expect(v.load[.chest] == nil)
        #expect(v.sets[.quads] == 1)
        #expect(v.sets[.hamstrings] == nil, "a helper at .25 is not a set")
    }

    /// Right and left each give half: together one bilateral set.
    @Test func sidesMakeOneSet() throws {
        let v = MuscleVolume(sessions: [session([done("Split Squat R", 40), done("Split Squat L", 40)])],
                             resolver: try resolver())
        #expect(close(v.load[.quads], 40.0 / 60))
        #expect(v.sets[.quads] == 1)
    }

    @Test func cardioCountsHalf() throws {
        let v = MuscleVolume(sessions: [session([done("Standing Jacks", 40)])], resolver: try resolver())
        #expect(close(v.load[.calves], 40.0 / 60 * 0.5 * 0.5))
    }

    @Test func stretchingOnlyOutlines() throws {
        let v = MuscleVolume(sessions: [session([done("Child's Pose", 30, of: 30)])], resolver: try resolver())
        #expect(v.load.isEmpty)
        #expect(v.stretched == [.lowerBack, .upperBack])
    }

    @Test func breathingCountsForNothing() throws {
        let v = MuscleVolume(sessions: [session([done("Inhale Exhale", 30, of: 30)])], resolver: try resolver())
        #expect(v.load.isEmpty)
        #expect(v.stretched.isEmpty)
        #expect(v.unmappedSeconds == 0)
    }

    /// The same half-length rule as `exercisesDone`: under half is a skip.
    @Test func aSkipGivesNothing() throws {
        let v = MuscleVolume(sessions: [session([done("Squats", 19), done("Push Ups", 20)])], resolver: try resolver())
        #expect(v.load[.quads] == nil)
        #expect(close(v.load[.chest], 20.0 / 60))
    }

    @Test func partialWorkCountsByTime() throws {
        let v = MuscleVolume(sessions: [session([done("Squats", 30)])], resolver: try resolver())
        #expect(close(v.load[.quads], 0.5))
    }

    @Test func unknownExercisesShowAsNotMapped() throws {
        let v = MuscleVolume(sessions: [session([done("Moonwalk", 30), done("Squats", 40)])], resolver: try resolver())
        #expect(v.unmappedSeconds == 30)
        #expect(v.load[.quads] != nil)
    }

    @Test func untrainedInMuscleOrder() throws {
        let v = MuscleVolume(sessions: [session([done("Squats", 40)])], resolver: try resolver())
        #expect(v.untrained.first == .chest)
        #expect(!v.untrained.contains(.quads))
        #expect(!v.untrained.contains(.hamstrings))
        #expect(v.untrained.count == 11)
    }
}

@Suite("Muscle week")
struct MuscleWeekPeriodTests {
    /// Monday to Sunday, in the calendar's time zone.
    @Test func weekStartsMonday() {
        let week = MuscleVolume.week(containing: date(2026, 12, 10), calendar: calendar)
        #expect(week.start == calendar.startOfDay(for: date(2026, 12, 7)))
        #expect(week.end == calendar.startOfDay(for: date(2026, 12, 14)))
        let sunday = MuscleVolume.week(containing: date(2026, 12, 13, 23), calendar: calendar)
        #expect(sunday.start == week.start)
    }

    @Test func onlySessionsInThePeriodCount() throws {
        let week = MuscleVolume.week(containing: date(2026, 12, 10), calendar: calendar)
        let sessions = [session([done("Squats", 40)], on: date(2026, 12, 6, 20)),
                        session([done("Push Ups", 40)], on: date(2026, 12, 7, 0))]
        let v = MuscleVolume(sessions: sessions, resolver: try resolver(), in: week)
        #expect(v.load[.quads] == nil)
        #expect(v.load[.chest] != nil)
    }
}

@Suite("Muscle sessions")
struct MuscleSessionTests {
    private func timeline(_ id: String) throws -> WorkoutTimeline {
        try #require(WorkoutTimeline.bundled(id, bundle: bundle))
    }

    private func record(_ kind: WorkoutRecord.Kind = .video, video: String? = "cbKkB3POqaY", done: Int? = nil,
                        count: Int? = nil) -> WorkoutRecord {
        WorkoutRecord(id: UUID(), kind: kind, videoID: video, title: "", start: date(2026, 12, 8), duration: 1600,
                      exercisesDone: done, exerciseCount: count, activeEnergy: nil, averageHeartRate: nil, dumbbellKg: nil)
    }

    @Test func walksDontColourMuscles() throws {
        #expect(MuscleSession(record: record(.walk, video: nil), timeline: nil) == nil)
    }

    /// Recorded by name, so editing the workout later doesn't move old seconds to another exercise.
    @Test func recordedSecondsAreUsed() throws {
        let s = try #require(MuscleSession(record: record(), timeline: try timeline("cbKkB3POqaY"),
                                           recorded: [MuscleExerciseDone(name: "Squats", seconds: 40, plannedSeconds: nil),
                                                      MuscleExerciseDone(name: "Moonwalk", seconds: 12, plannedSeconds: 30)]))
        #expect(!s.estimated)
        #expect(s.exercises.count == 2)
        #expect(s.exercises.first == MuscleExerciseDone(name: "Squats", seconds: 40, plannedSeconds: 40),
                "a missing planned length comes from the timeline")
        #expect(s.exercises.last == MuscleExerciseDone(name: "Moonwalk", seconds: 12, plannedSeconds: 30))
    }

    /// "Always skip" exercises are left out of an estimate, and the share is of the rest.
    @Test func estimatesLeaveOutAlwaysSkipped() throws {
        let t = try timeline("cbKkB3POqaY")
        let skipped: Set<Int> = [1, 2, 3, 4, 5, 6]
        let s = try #require(MuscleSession(record: record(done: 31, count: 37), timeline: t, alwaysSkipped: skipped))
        #expect(s.exercises.count == 31)
        #expect(!s.exercises.contains { $0.name == "Squats" })
        #expect(s.exercises.first?.seconds == 40)
    }

    /// Old records: every exercise at the share of the workout that was done, marked estimated.
    @Test func oldRecordsAreEstimated() throws {
        let t = try timeline("cbKkB3POqaY")
        let s = try #require(MuscleSession(record: record(done: 37, count: 74), timeline: t))
        #expect(s.estimated)
        #expect(s.exercises.count == t.exerciseCount)
        #expect(s.exercises.first?.seconds == 20)
        #expect(s.exercises.first?.plannedSeconds == nil, "an estimate isn't held to the half rule")
    }

    @Test func noTimelineNoSession() {
        #expect(MuscleSession(record: record(done: 10, count: 20), timeline: nil) == nil)
    }
}

@Suite("Muscle levels")
struct MuscleLevelTests {
    /// The plan done in full: Mon, Wed, Fri bodyweight; Tue, Thu weights.
    private func planWeek() throws -> MuscleVolume {
        let a = try #require(WorkoutTimeline.bundled("cbKkB3POqaY", bundle: bundle))
        let b = try #require(WorkoutTimeline.bundled("WxAkMuXERBE", bundle: bundle))
        return MuscleVolume.reference(bodyweight: a, weights: b, resolver: try resolver())
    }

    @Test func thePlanWeekIsFullForEveryTrainedMuscle() throws {
        let ref = try planWeek()
        let levels = MuscleLevels(reference: ref)
        var full = 0
        for m in MuscleID.allCases where levels.full(for: m) == ref.load[m] {
            #expect(levels.level(for: m, load: ref.load[m]) == 4, "\(m)")
            full += 1
        }
        #expect(full >= 10, "most muscles keep their own reference")
    }

    @Test func stepsBelowFull() throws {
        let ref = try planWeek()
        let levels = MuscleLevels(reference: ref)
        let full = try #require(ref.load[.quads])
        #expect(levels.level(for: .quads, load: full * 0.6) == 3)
        #expect(levels.level(for: .quads, load: full * 0.3) == 2)
        #expect(levels.level(for: .quads, load: full * 0.05) == 1)
        #expect(levels.level(for: .quads, load: 0) == 0)
        #expect(levels.level(for: .quads, load: nil) == 0)
    }

    /// A muscle the plan barely trains is held to a quarter of the median, so one set doesn't flash full lime,
    /// and the scale has no cliff.
    @Test func lightlyTrainedMusclesUseTheMedian() {
        let ref = MuscleVolume(load: [.quads: 10, .glutes: 8, .chest: 6, .calves: 0.1])
        let levels = MuscleLevels(reference: ref)
        #expect(levels.full(for: .calves) == 2, "a quarter of the median at least")
        #expect(levels.full(for: .forearms) == 2)
        #expect(levels.full(for: .quads) == 10)
    }

    @Test func theScaleIsContinuous() {
        let below = MuscleLevels(reference: MuscleVolume(load: [.quads: 8, .glutes: 8, .chest: 8, .traps: 1.99]))
        let above = MuscleLevels(reference: MuscleVolume(load: [.quads: 8, .glutes: 8, .chest: 8, .traps: 2.01]))
        #expect(abs(below.full(for: .traps) - above.full(for: .traps)) < 0.05)
    }
}
