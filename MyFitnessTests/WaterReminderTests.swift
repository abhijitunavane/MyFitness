import Foundation
import Testing

@Suite("Water reminders")
struct WaterReminderTests {
    private var cal: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/London")!
        return c
    }

    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        cal.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    private func hm(_ d: Date) -> String {
        String(format: "%d %02d:%02d", cal.component(.day, from: d), cal.component(.hour, from: d), cal.component(.minute, from: d))
    }

    // MARK: Modes

    @Test func defaultsToOnceADayAt3pmOnlyIfBehind() {
        let plan = WaterPlan.standard
        #expect(plan.reminderMode == .once)
        #expect(plan.onlyIfBehind)
        #expect(plan.reminderMinutes == [15 * 60])
    }

    @Test func everyHourFrom9To21IsThirteen() {
        var plan = WaterPlan.standard
        plan.reminderMode = .every
        #expect(plan.reminderEveryMinutes == 60)
        #expect(plan.reminderMinutes.count == 13)
        #expect(plan.reminderMinutes.first == 9 * 60)
        #expect(plan.reminderMinutes.last == 21 * 60)
        plan.reminderEveryMinutes = 90
        #expect(plan.reminderMinutes == [540, 630, 720, 810, 900, 990, 1080, 1170, 1260])
        plan.reminderUntilMinute = 8 * 60   // ends before it starts: none
        #expect(plan.reminderMinutes.isEmpty)
    }

    @Test func atSetTimesSortedAndUnique() {
        var plan = WaterPlan.standard
        plan.reminderMode = .times
        #expect(plan.reminderTimes == [9 * 60, 15 * 60, 21 * 60])
        let added = plan.addTime(12 * 60)
        let again = plan.addTime(12 * 60)   // already there
        #expect(added && !again)
        #expect(plan.reminderMinutes == [540, 720, 900, 1260])
        plan.removeTime(720)
        #expect(plan.reminderTimes == [540, 900, 1260])
        plan.changeTime(900, to: 16 * 60 + 30)
        #expect(plan.reminderTimes == [540, 990, 1260])
    }

    /// Editing a time keeps its row in place (the picker stays open); the schedule is sorted
    /// and without repeats all the same.
    @Test func editingATimeKeepsItsPlace() {
        var plan = WaterPlan.standard
        plan.reminderMode = .times
        plan.changeTime(540, to: 22 * 60)
        #expect(plan.reminderTimes == [1320, 900, 1260])
        #expect(plan.reminderMinutes == [900, 1260, 1320])
        plan.changeTime(1320, to: 900)
        #expect(plan.reminderTimes == [900, 900, 1260])
        #expect(plan.reminderMinutes == [900, 1260])
    }

    @Test func atMostTwelveTimesAndNeverNone() {
        var plan = WaterPlan.standard
        plan.reminderTimes = [600]
        plan.removeTime(600)
        #expect(plan.reminderTimes == [600])
        for h in 0..<14 { plan.addTime(h * 60 + 5) }
        #expect(plan.reminderTimes.count == WaterPlan.maxTimes)
    }

    @Test func quickPickSpreadsTimesAcrossTheDayToTheQuarterHour() {
        var plan = WaterPlan.standard
        plan.spreadTimes(3)
        #expect(plan.reminderTimes == [540, 900, 1260])
        plan.spreadTimes(2)
        #expect(plan.reminderTimes == [540, 1260])
        plan.spreadTimes(4)
        #expect(plan.reminderTimes == [540, 780, 1020, 1260])
        plan.spreadTimes(6)   // every 2 h 24 min, to the nearest 15 min
        #expect(plan.reminderTimes == [540, 690, 825, 975, 1110, 1260])
    }

    @Test func partOfDayNames() {
        #expect(WaterPlan.partOfDay(9 * 60) == "Morning")
        #expect(WaterPlan.partOfDay(15 * 60) == "Afternoon")
        #expect(WaterPlan.partOfDay(21 * 60) == "Evening")
    }

    // MARK: Behind

    /// The k-th of n reminders expects k/(n+1) of the goal: once a day is half the goal, as before;
    /// hourly 09–21, the 15:00 one (7th of 13) is also half.
    @Test func expectedAmountByEachReminder() {
        var plan = WaterPlan.standard
        #expect(plan.expectedMl(atMinute: 15 * 60) == 1500)
        plan.reminderMode = .every
        #expect(plan.expectedMl(atMinute: 15 * 60) == 1500)
        plan.reminderMode = .times
        #expect(plan.expectedMl(atMinute: 9 * 60) == 750)
        #expect(plan.expectedMl(atMinute: 21 * 60) == 2250)
        plan.goalMl = nil
        #expect(plan.expectedMl(atMinute: 21 * 60) == nil)
    }

    // MARK: Scheduling

    @Test func onceADaySkipsTodayWhenOnTrackOrPast() {
        let plan = WaterPlan.standard
        let behind = plan.reminders(from: at(7, 9), todayTotalMl: 500, days: 3, calendar: cal)
        #expect(behind.map { hm($0.date) } == ["7 15:00", "8 15:00", "9 15:00"])
        let onTrack = plan.reminders(from: at(7, 9), todayTotalMl: 1600, days: 3, calendar: cal)
        #expect(onTrack.map { hm($0.date) } == ["8 15:00", "9 15:00"])   // days are calendar days
        let late = plan.reminders(from: at(7, 18), todayTotalMl: 0, days: 2, calendar: cal)
        #expect(late.map { hm($0.date) } == ["8 15:00"])
    }

    @Test func everyHourSkipsTheOnesYoureAheadOf() {
        var plan = WaterPlan.standard
        plan.reminderMode = .every
        plan.reminderFromMinute = 9 * 60
        plan.reminderUntilMinute = 12 * 60   // 09, 10, 11, 12: expects 600, 1200, 1800, 2400
        let today = plan.reminders(from: at(7, 9, 30), todayTotalMl: 1300, days: 1, calendar: cal)
        #expect(today.map { hm($0.date) } == ["7 11:00", "7 12:00"])
        #expect(today.first?.expectedMl == 1800)
    }

    @Test func notOnlyIfBehindRemindsEveryTimeUntilTheGoal() {
        var plan = WaterPlan.standard
        plan.reminderMode = .times
        plan.onlyIfBehind = false
        let ahead = plan.reminders(from: at(7, 8), todayTotalMl: 2900, days: 1, calendar: cal)
        #expect(ahead.count == 3)
        let done = plan.reminders(from: at(7, 8), todayTotalMl: 3000, days: 2, calendar: cal)
        #expect(done.map { hm($0.date) } == ["8 09:00", "8 15:00", "8 21:00"])
    }

    @Test func withoutAGoalItStillReminds() {
        var plan = WaterPlan.standard
        plan.goalMl = nil
        let dates = plan.reminders(from: at(7, 9), todayTotalMl: 5000, days: 2, calendar: cal)
        #expect(dates.map { hm($0.date) } == ["7 15:00", "8 15:00"])
    }

    @Test func offMeansNone() {
        var plan = WaterPlan.standard
        plan.reminderOn = false
        #expect(plan.reminders(from: at(7, 9), todayTotalMl: 0, days: 3, calendar: cal).isEmpty)
    }

    /// iOS keeps at most 64 pending notifications for an app; water takes up to 40 of them.
    @Test func cappedAtFortyPending() {
        var plan = WaterPlan.standard
        plan.reminderMode = .every
        plan.reminderEveryMinutes = 30
        let dates = plan.reminders(from: at(7, 6), todayTotalMl: 0, days: 14, calendar: cal)
        #expect(dates.count == WaterPlan.maxPendingReminders)
        #expect(WaterPlan.maxPendingReminders == 40)
        #expect(dates == dates.sorted { $0.date < $1.date })
    }

    @Test func eachReminderHasItsOwnID() {
        var plan = WaterPlan.standard
        plan.reminderMode = .every
        let r = plan.reminders(from: at(7, 6), todayTotalMl: 0, days: 2, calendar: cal)
        #expect(Set(r.map { $0.id(calendar: cal) }).count == r.count)
        #expect(r.allSatisfy { $0.id(calendar: cal).hasPrefix(WaterPlan.reminderIDPrefix) })
        #expect(r.first?.id(calendar: cal) == "water-reminder.2026-12-07T09:00")
    }

    // MARK: Wording

    @Test func bodySaysWhereYouAreAndWhereYoudBe() {
        let plan = WaterPlan.standard
        #expect(plan.reminderTitle == "Time for some water")
        let today = WaterReminder(date: at(7, 13), expectedMl: 1000, isToday: true)
        #expect(plan.reminderBody(today, totalMl: 750) == "0.75 L so far. You'd be at 1 L by now to reach 3 L today.")
        let later = WaterReminder(date: at(8, 13), expectedMl: 1000, isToday: false)
        #expect(plan.reminderBody(later, totalMl: 750) == "Aim for 1 L by now to reach 3 L today.")
        let ahead = WaterReminder(date: at(7, 13), expectedMl: 1000, isToday: true)
        #expect(plan.reminderBody(ahead, totalMl: 1250) == "1.25 L so far of your 3 L goal.")
        let noGoal = WaterReminder(date: at(7, 13), expectedMl: nil, isToday: true)
        #expect(plan.reminderBody(noGoal, totalMl: 500) == "0.50 L so far today.")
        #expect(plan.reminderBody(WaterReminder(date: at(8, 13), expectedMl: nil, isToday: false), totalMl: 0)
                == "A glass now keeps you going.")
    }

    @Test func expectedAmountIsShownToTheNearest50Ml() {
        let plan = WaterPlan.standard
        let r = WaterReminder(date: at(7, 9), expectedMl: 214.3, isToday: false)
        #expect(plan.reminderBody(r, totalMl: 0) == "Aim for 200 ml by now to reach 3 L today.")
    }

    // MARK: Notification buttons

    @Test func buttonsLogEachSizeOrSnooze() {
        let plan = WaterPlan.standard
        let glass = plan.sizes[0]
        let id = WaterReminderAction.log(glass).identifier
        #expect(WaterReminderAction(identifier: id, plan: plan) == .log(glass))
        #expect(WaterReminderAction(identifier: WaterReminderAction.snooze.identifier, plan: plan) == .snooze)
        #expect(WaterReminderAction(identifier: "water.log.\(UUID())", plan: plan) == nil)   // a size since deleted
        #expect(WaterReminderAction.all(for: plan).map(\.title) == ["Log Glass, 250 ml", "Log Bottle, 750 ml", "Remind me in 30 min"])
        #expect(WaterReminderAction.snoozeMinutes == 30)
    }

    // MARK: Saved plans

    @Test func aPlanSavedBeforeTheModesStillLoads() throws {
        let old = #"{"sizes":[{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","name":"Glass","ml":250}],"goalMl":2000,"reminderOn":false,"reminderHour":16,"reminderMinute":30}"#
        let plan = try JSONDecoder().decode(WaterPlan.self, from: Data(old.utf8))
        #expect(plan.goalMl == 2000)
        #expect(!plan.reminderOn)
        #expect(plan.reminderMinutes == [16 * 60 + 30])
        #expect(plan.reminderMode == .once)
        #expect(plan.onlyIfBehind)
        #expect(plan.reminderTimes == [540, 900, 1260])
    }

    /// Before the modes a goal of Off meant no reminder at all; those plans keep none.
    @Test func anOldPlanWithTheGoalOffKeepsNoReminder() throws {
        let old = #"{"sizes":[{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","name":"Glass","ml":250}],"reminderOn":true,"reminderHour":15,"reminderMinute":0}"#
        let plan = try JSONDecoder().decode(WaterPlan.self, from: Data(old.utf8))
        #expect(plan.goalMl == nil)
        #expect(!plan.reminderOn)
        var now = WaterPlan.standard   // a new plan with the goal Off may still remind
        now.goalMl = nil
        let again = try JSONDecoder().decode(WaterPlan.self, from: JSONEncoder().encode(now))
        #expect(again.reminderOn)
    }

    @Test func modesSurviveTheTripToTheWatch() {
        var plan = WaterPlan.standard
        plan.reminderMode = .times
        plan.spreadTimes(4)
        plan.onlyIfBehind = false
        #expect(WaterPlan(message: plan.merged(into: [:])) == plan)
    }
}
