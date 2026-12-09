import Foundation
import Testing

private final class Token {}
private var cal: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "Asia/Kolkata")!
    c.locale = Locale(identifier: "en_GB")
    return c
}()
private func date(_ m: Int, _ d: Int) -> Date {
    cal.date(from: DateComponents(year: 2026, month: m, day: d, hour: 9))!
}
private let program = Program(start: cal.date(from: DateComponents(year: 2026, month: 11, day: 30))!, calendar: cal)
private func workouts() throws -> [WorkoutTimeline] {
    try ["cbKkB3POqaY", "WxAkMuXERBE"].map { try #require(WorkoutTimeline.bundled($0, bundle: Bundle(for: Token.self))) }
}

@Suite("Watch home: the Today page")
struct WatchTodayTests {
    @Test func aVideoDayOffersItsWorkoutWithWeightAndLength() throws {
        let today = WatchToday(program: program, workouts: try workouts(), on: date(12, 8))   // Tue, week 2
        #expect(today.heading == "TUESDAY · WEEK 2")
        #expect(today.start == .video("WxAkMuXERBE"))
        #expect(today.title == (try workouts())[1].title)
        #expect(today.detail == "3 kg · 35 min")
    }

    @Test func theHeadingIsEnglishWhateverTheDeviceLanguage() throws {
        var german = cal
        german.locale = Locale(identifier: "de_DE")
        let p = Program(start: program.start, calendar: german)
        #expect(WatchToday(program: p, workouts: try workouts(), on: date(12, 8)).heading == "TUESDAY · WEEK 2")
    }

    @Test func theDetailMatchesTheComplication() throws {
        let p = Program(start: program.start, calendar: cal)
        let d = date(12, 8)
        #expect(WatchToday(program: p, workouts: try workouts(), on: d).detail
                == p.complicationDetail(on: d, bundle: Bundle(for: Token.self)))
    }

    @Test func aBodyweightDayHasNoWeight() throws {
        let today = WatchToday(program: program, workouts: try workouts(), on: date(12, 7))   // Mon
        #expect(today.start == .video("cbKkB3POqaY"))
        #expect(today.detail == "28 min")
    }

    @Test func aLighterWeekSuggestsAKiloLess() throws {
        let today = WatchToday(program: program, workouts: try workouts(), on: date(12, 22))  // Tue, week 4
        #expect(today.detail == "2 kg · 35 min")
    }

    @Test func aLighterWeekSaysSoOnDumbbellDays() throws {
        let tuesday = WatchToday(program: program, workouts: try workouts(), on: date(12, 22))  // week 4
        #expect(tuesday.lighterWeek == WatchToday.LighterWeek(kg: 2, usualKg: 3))
        #expect(tuesday.lighterWeek?.title == "Dumbbells 2 kg, a kilo under usual")
        #expect(tuesday.lighterWeek?.backTo == "Back to 3 kg on Monday.")
        #expect(WatchToday(program: program, workouts: try workouts(), on: date(12, 21)).lighterWeek == nil)  // bodyweight
        #expect(WatchToday(program: program, workouts: try workouts(), on: date(12, 15)).lighterWeek == nil)  // week 3
    }

    @Test func backToIsNextMondaysWeightEvenInANewPhase() throws {
        // Started Mon 1 Feb 2027: week 4 is 22-28 Feb, and Mon 1 Mar is already months 2-3 (5 kg).
        let feb = Program(start: cal.date(from: DateComponents(year: 2027, month: 2, day: 1))!, calendar: cal)
        let tuesday = cal.date(from: DateComponents(year: 2027, month: 2, day: 23, hour: 9))!
        let today = WatchToday(program: feb, workouts: try workouts(), on: tuesday)
        #expect(today.lighterWeek?.backTo == "Back to 5 kg on Monday.")
    }

    @Test func aWalkDayStartsABriskWalk() throws {
        let today = WatchToday(program: program, workouts: try workouts(), on: date(12, 12))  // Sat
        #expect(today.start == .walk(brisk: true))
        #expect(today.title == "Brisk walk")
        #expect(today.detail == "45–60 min")
    }

    @Test func aRestDayOffersAnEasyWalk() throws {
        let today = WatchToday(program: program, workouts: try workouts(), on: date(12, 13))  // Sun
        #expect(today.start == .rest)
        #expect(today.title == "Rest day")
    }

    @Test func aVideoThatIsGoneMakesItARestDay() throws {
        let only = try workouts().filter { $0.videoID != "WxAkMuXERBE" }
        let today = WatchToday(program: program, workouts: only, on: date(12, 8))
        #expect(today.start == .rest)
    }

    @Test func otherWorkoutsLeaveOutTodays() throws {
        let all = try workouts()
        let tuesday = WatchToday(program: program, workouts: all, on: date(12, 8))
        #expect(tuesday.others(all).map(\.videoID) == ["cbKkB3POqaY"])
        let saturday = WatchToday(program: program, workouts: all, on: date(12, 12))
        #expect(saturday.others(all).map(\.videoID) == ["cbKkB3POqaY", "WxAkMuXERBE"])
    }
}
