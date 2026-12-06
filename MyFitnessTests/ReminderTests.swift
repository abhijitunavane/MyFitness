import Foundation
import Testing

private var cal: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "Asia/Kolkata")!
    return c
}()
private func date(_ y: Int, _ m: Int, _ d: Int, hour: Int = 9, minute: Int = 0) -> Date {
    cal.date(from: DateComponents(year: y, month: m, day: d, hour: hour, minute: minute))!
}
private let program = Program(start: date(2026, 11, 30, hour: 0), calendar: cal)
private final class Token {}
private let testBundle = Bundle(for: Token.self)
private func walk(_ d: Date) -> WorkoutRecord { .walk(id: UUID(), brisk: true, start: d, end: d.addingTimeInterval(3000)) }

@Suite("Workout reminders")
struct ReminderTests {
    private let at7 = ReminderTime(hour: 7, minute: 0)

    @Test func oneReminderPerPlannedDayAtTheChosenTime() {
        // Sunday 6 Dec, 8 am: the next 7 days are Mon 7 … Sun 13; Sunday is a rest day.
        let r = Reminders.plan(program: program, records: [], now: date(2026, 12, 6, hour: 8), days: 7, time: at7, bundle: testBundle)
        #expect(r.count == 6)
        #expect(r.first?.date == date(2026, 12, 7, hour: 7))
        #expect(r.last?.date == date(2026, 12, 12, hour: 7))
        #expect(!r.contains { cal.component(.weekday, from: $0.date) == 1 })
    }

    @Test func todayIsIncludedOnlyIfTheTimeIsStillAhead() {
        let early = Reminders.plan(program: program, records: [], now: date(2026, 12, 7, hour: 6), days: 1, time: at7, bundle: testBundle)
        #expect(early.map(\.date) == [date(2026, 12, 7, hour: 7)])
        let late = Reminders.plan(program: program, records: [], now: date(2026, 12, 7, hour: 8), days: 1, time: at7, bundle: testBundle)
        #expect(late.isEmpty)
    }

    @Test func noReminderOnADayAlreadyDone() {
        let r = Reminders.plan(program: program, records: [walk(date(2026, 12, 7, hour: 6))],
                               now: date(2026, 12, 7, hour: 6, minute: 30), days: 2, time: at7, bundle: testBundle)
        #expect(r.map(\.date) == [date(2026, 12, 8, hour: 7)])
    }

    @Test func saysWhatToDoAndWithWhatWeight() throws {
        let r = Reminders.plan(program: program, records: [], now: date(2026, 12, 6, hour: 8), days: 7, time: at7, bundle: testBundle)
        let tuesday = try #require(r.first { cal.component(.weekday, from: $0.date) == 3 })
        #expect(tuesday.title.contains(PlannedWorkout.video(PlannedWorkout.dumbbellHIIT).title))
        #expect(tuesday.body.contains("3 kg"))
        let saturday = try #require(r.first { cal.component(.weekday, from: $0.date) == 7 })
        #expect(saturday.title.contains("Brisk walk"))
    }

    @Test func mentionsALighterWeek() throws {
        // Week 4 starts Mon 21 Dec; the dumbbell day is Tue 22 Dec.
        let r = Reminders.plan(program: program, records: [], now: date(2026, 12, 21, hour: 8), days: 2, time: at7, bundle: testBundle)
        let tuesday = try #require(r.first)
        #expect(tuesday.body.contains("Lighter week"))
        #expect(tuesday.body.contains("2 kg"))
    }

    @Test func identifiersAreStablePerDay() {
        let a = Reminders.plan(program: program, records: [], now: date(2026, 12, 6, hour: 8), days: 3, time: at7, bundle: testBundle)
        let b = Reminders.plan(program: program, records: [], now: date(2026, 12, 6, hour: 9), days: 3, time: at7, bundle: testBundle)
        #expect(a.map(\.id) == b.map(\.id))
        #expect(Set(a.map(\.id)).count == a.count)
        #expect(a.allSatisfy { $0.id.hasPrefix(Reminders.idPrefix) })
    }
}

@Suite("What Siri says about today")
struct TodaySummaryTests {
    @Test func dumbbellDaySaysTheWeight() {
        let text = program.todaySummary(on: date(2026, 12, 8), records: [], bundle: testBundle)
        #expect(text.contains(PlannedWorkout.video(PlannedWorkout.dumbbellHIIT).title))
        #expect(text.contains("3 kg"))
    }

    @Test func restDaySaysSo() {
        let text = program.todaySummary(on: date(2026, 12, 6), records: [], bundle: testBundle)
        #expect(text.contains("rest"))
    }

    @Test func aDayAlreadyDoneSaysWellDone() {
        let d = date(2026, 12, 5, hour: 7)
        let text = program.todaySummary(on: date(2026, 12, 5, hour: 9), records: [walk(d)], bundle: testBundle)
        #expect(text.hasPrefix("Done for today"))
    }

    @Test func lighterWeekIsMentioned() {
        let text = program.todaySummary(on: date(2026, 12, 22), records: [], bundle: testBundle)
        #expect(text.contains("lighter week"))
    }
}
