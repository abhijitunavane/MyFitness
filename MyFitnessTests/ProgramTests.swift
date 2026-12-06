import Foundation
import Testing

private var cal: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "Asia/Kolkata")!
    return c
}()
private func date(_ y: Int, _ m: Int, _ d: Int, hour: Int = 9) -> Date {
    cal.date(from: DateComponents(year: y, month: m, day: d, hour: hour))!
}
private let program = Program(start: date(2026, 11, 30, hour: 0), calendar: cal)

@Suite("Weekly plan")
struct WeeklyPlanTests {
    @Test(arguments: [
        (30, PlannedWorkout.video("cbKkB3POqaY")),   // Mon 30 Nov
        (1, .video("WxAkMuXERBE")),                  // Tue 1 Dec
        (2, .video("cbKkB3POqaY")),
        (3, .video("WxAkMuXERBE")),
        (4, .video("cbKkB3POqaY")),                  // Fri
        (5, .briskWalk),                             // Sat
        (6, .easyWalkOrRest),                        // Sun
    ])
    func eachDayHasItsWorkout(day: Int, expected: PlannedWorkout) {
        let d = day == 30 ? date(2026, 11, 30) : date(2026, 12, day)
        #expect(program.plan(on: d) == expected)
    }

    @Test func onlySundayIsARestDay() {
        #expect(program.plan(on: date(2026, 12, 6)).isRestDay)
        #expect(!program.plan(on: date(2026, 12, 5)).isRestDay)
    }
}

@Suite("Program phases")
struct ProgramPhaseTests {
    @Test func weeksCountFromTheStartMonday() {
        #expect(program.week(on: date(2026, 11, 30)) == 1)
        #expect(program.week(on: date(2026, 12, 6, hour: 23)) == 1)
        #expect(program.week(on: date(2026, 12, 7)) == 2)
        #expect(program.week(on: date(2026, 11, 1)) == 1)       // before the start counts as week 1
    }

    @Test func everyFourthWeekIsLighter() {
        #expect(!program.isLighterWeek(on: date(2026, 12, 14)))  // week 3
        #expect(program.isLighterWeek(on: date(2026, 12, 21)))   // week 4
        #expect(program.isLighterWeek(on: date(2027, 1, 18)))    // week 8
    }

    @Test func phasesFollowTheMonths() {
        #expect(program.phase(on: date(2026, 12, 4)) == .month1)
        #expect(program.phase(on: date(2027, 1, 4)) == .months2to3)
        #expect(program.phase(on: date(2027, 2, 26)) == .months2to3)
        #expect(program.phase(on: date(2027, 3, 1)) == .months4to6)
        #expect(program.phase(on: date(2027, 9, 1)) == .months4to6)   // stays in the last phase
    }

    @Test func weightRangesMatchTheBrief() {
        #expect(Program.Phase.month1.weightRange == "2–4 kg")
        #expect(Program.Phase.months2to3.weightRange == "5 kg")
        #expect(Program.Phase.months4to6.weightRange == "6–8 kg")
    }

    @Test func suggestedWeightDropsInALighterWeek() {
        #expect(program.suggestedKg(on: date(2026, 12, 1)) == 3)
        #expect(program.suggestedKg(on: date(2026, 12, 22)) == 2)     // week 4
        #expect(program.suggestedKg(on: date(2027, 1, 5)) == 5)
        #expect(program.suggestedKg(on: date(2027, 3, 2)) == 7)
    }
}

private func rec(_ d: Date, kind: WorkoutRecord.Kind = .video, minutes: Double = 30, kg: Double? = nil,
                 kcal: Double? = nil) -> WorkoutRecord {
    WorkoutRecord(id: UUID(), kind: kind, videoID: kind == .video ? "WxAkMuXERBE" : nil, title: "W", start: d,
                  duration: minutes * 60, exercisesDone: kind == .video ? 30 : nil, exerciseCount: nil,
                  activeEnergy: kcal, averageHeartRate: nil, dumbbellKg: kg)
}

@Suite("Progress")
struct ProgressStatsTests {
    @Test func weeklyTotalsGroupByProgramWeek() {
        let records = [rec(date(2026, 11, 30)), rec(date(2026, 12, 2), kcal: 200), rec(date(2026, 12, 8), minutes: 45)]
        let weeks = program.weeklyTotals(records)
        #expect(weeks.map(\.week) == [1, 2])
        #expect(weeks[0].workouts == 2)
        #expect(weeks[0].minutes == 60)
        #expect(weeks[0].activeEnergy == 200)
        #expect(weeks[1].minutes == 45)
    }

    @Test func weightTrendIsOldestFirstAndOnlyLogged() {
        let records = [rec(date(2026, 12, 8), kg: 4), rec(date(2026, 12, 3)), rec(date(2026, 12, 1), kg: 3)]
        #expect(Program.weightTrend(records).map(\.kg) == [3, 4])
    }

    @Test func plannedDaysDoneThisWeek() {
        // Mon done, Tue done, Wed missed; asked on Thursday.
        let records = [rec(date(2026, 11, 30)), rec(date(2026, 12, 1))]
        let status = program.weekStatus(records, today: date(2026, 12, 3))
        #expect(status.map(\.state) == [.done, .done, .missed, .today, .upcoming, .upcoming, .rest])
    }
}

@Suite("Streaks: planned days done in a row; rest days don't break them")
struct StreakTests {
    /// Records on the given days of Dec 2026 (30 = Mon 30 Nov).
    private func done(_ days: [Int]) -> [WorkoutRecord] {
        days.map { rec($0 == 30 ? date(2026, 11, 30) : date(2026, 12, $0)) }
    }

    @Test func countsPlannedDaysDoneInARow() {
        // Mon 30 Nov – Fri 4 Dec all done; asked on Fri after the workout.
        #expect(program.streak(done([30, 1, 2, 3, 4]), today: date(2026, 12, 4, hour: 20)) == 5)
    }

    @Test func todayNotDoneYetDoesntBreakIt() {
        #expect(program.streak(done([30, 1, 2, 3]), today: date(2026, 12, 4, hour: 8)) == 4)
    }

    @Test func aMissedPlannedDayBreaksIt() {
        // Wed 2 Dec missed.
        #expect(program.streak(done([30, 1, 3, 4]), today: date(2026, 12, 4, hour: 20)) == 2)
    }

    @Test func sundayRestDoesntBreakIt() {
        // Mon–Sat done, Sun 6 Dec rest, Mon 7 Dec done.
        #expect(program.streak(done([30, 1, 2, 3, 4, 5, 7]), today: date(2026, 12, 7, hour: 20)) == 7)
        // And on Monday morning, before the workout.
        #expect(program.streak(done([30, 1, 2, 3, 4, 5]), today: date(2026, 12, 7, hour: 8)) == 6)
    }

    @Test func aWorkoutOnARestDayCountsToo() {
        #expect(program.streak(done([5, 6]), today: date(2026, 12, 6, hour: 20)) == 2)
    }

    @Test func noWorkoutsNoStreak() {
        #expect(program.streak([], today: date(2026, 12, 4)) == 0)
    }

    @Test func stopsAtTheProgramStart() {
        #expect(program.streak(done([30]), today: date(2026, 11, 30, hour: 20)) == 1)
    }

    @Test func bestStreakFindsTheLongestRun() {
        // 30 Nov–1 Dec (2), miss Wed 2, then Thu 3 – Mon 7 with Sun rest (4 + rest).
        let records = done([30, 1, 3, 4, 5, 7])
        #expect(program.bestStreak(records, today: date(2026, 12, 8, hour: 8)) == 4)
    }
}

private final class ProgramToken {}

@Suite("Watch-face complication")
struct ComplicationTests {
    @Test func shortLabelsFitSmallComplications() {
        #expect(PlannedWorkout.video(PlannedWorkout.bodyweightHIIT).shortTitle == "HIIT")
        #expect(PlannedWorkout.video(PlannedWorkout.dumbbellHIIT).shortTitle == "Weights")
        #expect(PlannedWorkout.briskWalk.shortTitle == "Walk")
        #expect(PlannedWorkout.easyWalkOrRest.shortTitle == "Rest")
        #expect(PlannedWorkout.allCases.allSatisfy { $0.shortTitle.count <= 7 })
        #expect(PlannedWorkout.allCases.map(\.mediumTitle) == ["Bodyweight HIIT", "Dumbbell HIIT", "Brisk walk", "Rest day"])
    }

    @Test func rectangularShowsTheWeightOnDumbbellDays() {
        #expect(program.complicationDetail(on: date(2026, 12, 8), bundle: Bundle(for: ProgramToken.self)) == "3 kg · 35 min")
        #expect(program.complicationDetail(on: date(2026, 12, 7), bundle: Bundle(for: ProgramToken.self)) == "28 min")
        #expect(program.complicationDetail(on: date(2026, 12, 12)) == "45–60 min")
        #expect(program.complicationDetail(on: date(2026, 12, 6)) == "Easy walk or rest")
    }

    @Test func refreshesNowAndAtEachMidnight() {
        let now = date(2026, 12, 6, hour: 15)
        let dates = Program.complicationDates(from: now, days: 3, calendar: cal)
        #expect(dates == [now, date(2026, 12, 7, hour: 0), date(2026, 12, 8, hour: 0), date(2026, 12, 9, hour: 0)])
    }
}
