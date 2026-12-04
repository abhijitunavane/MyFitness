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
