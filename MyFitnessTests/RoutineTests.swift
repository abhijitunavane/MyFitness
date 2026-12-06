import Foundation
import Testing

private func day(_ y: Int, _ m: Int, _ d: Int) -> Date {
    Calendar.current.date(from: DateComponents(year: y, month: m, day: d, hour: 9))!
}

@Suite("Weekly routine")
struct WeeklyRoutineTests {
    @Test func standardMatchesTheBrief() {
        let r = WeeklyRoutine.standard
        #expect(r.days == [
            .video(PlannedWorkout.bodyweightHIIT), .video(PlannedWorkout.dumbbellHIIT),
            .video(PlannedWorkout.bodyweightHIIT), .video(PlannedWorkout.dumbbellHIIT),
            .video(PlannedWorkout.bodyweightHIIT), .briskWalk, .easyWalkOrRest,
        ])
    }

    @Test func programFollowsTheRoutine() {
        var program = Program.standard
        #expect(program.plan(on: day(2026, 12, 7)) == .video(PlannedWorkout.bodyweightHIIT))   // Monday
        program.routine.days[0] = .briskWalk
        #expect(program.plan(on: day(2026, 12, 7)) == .briskWalk)
        #expect(program.plan(on: day(2026, 12, 13)) == .easyWalkOrRest)                        // Sunday
    }

    @Test func removingAVideoTurnsItsDaysIntoRest() {
        var r = WeeklyRoutine.standard
        let affected = r.removeVideo(PlannedWorkout.dumbbellHIIT)
        #expect(affected == [1, 3])
        #expect(r.days[1] == .easyWalkOrRest)
        #expect(r.days[3] == .easyWalkOrRest)
        #expect(r.days[0] == .video(PlannedWorkout.bodyweightHIIT))
    }

    @Test func namesTheDaysThatUseAVideo() {
        #expect(WeeklyRoutine.standard.dayNames(using: PlannedWorkout.dumbbellHIIT) == ["Tuesday", "Thursday"])
        #expect(WeeklyRoutine.standard.dayNames(using: "abcdefghijk").isEmpty)
    }

    @Test func roundTripsThroughJSON() throws {
        var r = WeeklyRoutine.standard
        r.days[6] = .video("abcdefghijk")
        let back = try JSONDecoder().decode(WeeklyRoutine.self, from: JSONEncoder().encode(r))
        #expect(back == r)
    }

    @Test func badJSONFallsBackToNothing() {
        #expect((try? JSONDecoder().decode(WeeklyRoutine.self, from: Data(#"{"days":["rest"]}"#.utf8))) == nil)
    }

    @Test func importedVideosGetShortNames() {
        #expect(PlannedWorkout.video("abcdefghijk").shortTitle == "Video")
        #expect(PlannedWorkout.video(PlannedWorkout.dumbbellHIIT).shortTitle == "Weights")
    }
}

@Suite("Plan settings")
struct PlanSettingsTests {
    private func defaults() -> UserDefaults { UserDefaults(suiteName: "plan-\(UUID().uuidString)")! }

    @Test func defaultsToTheStandardProgram() {
        let s = PlanSettings(defaults: defaults())
        #expect(s.routine == .standard)
        #expect(s.program.start == Program.standard.start)
    }

    @Test func keepsChanges() {
        let d = defaults()
        let s = PlanSettings(defaults: d)
        s.routine.days[2] = .briskWalk
        s.setStart(day(2027, 1, 6))                    // a Wednesday
        let again = PlanSettings(defaults: d)
        #expect(again.routine.days[2] == .briskWalk)
        #expect(Calendar.current.component(.weekday, from: again.program.start) == 2)   // the Monday of that week
        #expect(Calendar.current.isDate(again.program.start, inSameDayAs: day(2027, 1, 4)))
    }

    @Test func roundTripsThroughAMessage() throws {
        let s = PlanSettings(defaults: defaults())
        s.routine.days[0] = .video("abcdefghijk")
        let watch = PlanSettings(defaults: defaults())
        let sync = try #require(PlanSync(message: PlanSync(s).merged(into: ["x": 1])))
        watch.apply(sync)
        #expect(watch.routine == s.routine)
        #expect(watch.program.start == s.program.start)
    }

    @Test func notifiesOnChange() {
        let s = PlanSettings(defaults: defaults())
        var count = 0
        s.onChange = { count += 1 }
        s.routine.days[0] = .briskWalk
        s.setStart(day(2027, 1, 4))
        #expect(count == 2)
    }
}
