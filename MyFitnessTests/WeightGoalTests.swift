import Foundation
import Testing

@Suite("Weight goal")
struct WeightGoalTests {
    private let d0 = Date(timeIntervalSince1970: 1_796_000_000)
    private func day(_ n: Double) -> Date { d0.addingTimeInterval(n * 86_400) }
    private func w(_ n: Double, _ kg: Double) -> BodyEntry { BodyEntry(kind: .weight, date: day(n), value: kg) }
    private var goal: WeightGoal { WeightGoal(kg: 75, by: day(180)) }

    @Test func weeklyRateOverTheLastFourWeeks() {
        let entries = [w(0, 86), w(1, 86), w(28, 83.6), w(29, 83.6)]
        #expect(WeightGoal.weeklyRate(entries, on: day(29)) == -0.6)
        #expect(WeightGoal.weeklyRate([w(0, 86), w(5, 85)], on: day(5)) == nil)      // under 2 weeks of data
    }

    @Test func statusFromTheRate() {
        #expect(goal.status(latest: 84, rate: -0.6) == .onTrack)
        #expect(goal.status(latest: 84, rate: -0.1) == .behind)
        #expect(goal.status(latest: 84, rate: 0.3) == .behind)
        #expect(goal.status(latest: 84, rate: -1.2) == .losingFast)
        #expect(goal.status(latest: 74.8, rate: -0.5) == .reached)
        #expect(goal.status(latest: 84, rate: nil) == nil)
    }

    @Test func theBandAndLineStartAtTheFirstWeighIn() {
        let entries = [w(0, 86), w(28, 84)]
        let plan = goal.plan(entries)!
        #expect(plan.start == day(0) && plan.startKg == 86)
        #expect(plan.line(at: day(180)) == 75)
        #expect(plan.band(at: day(28)) == (lo: 83, hi: 85))                  // 0.75 and 0.25 kg a week
        #expect(plan.band(at: day(365)).lo == 75)                            // never below the goal
        #expect(goal.plan([]) == nil)
    }

    @Test func thePlanStartsWhenTheGoalWasSet() {
        var g = WeightGoal(kg: 75, by: day(180))
        g.setOn = day(100); g.startKg = 84
        let plan = g.plan([w(-700, 95), w(0, 86)])!          // a weigh-in from two years ago in Health
        #expect(plan.start == day(100) && plan.startKg == 84)
    }

    @Test func rateEndsAtTheLatestWeighIn() {
        let entries = [w(0, 86), w(28, 83.6)]
        #expect(WeightGoal.weeklyRate(entries, on: day(40)) == -0.6)
    }

    @Test func noRateWhenTheLatestWeighInIsOld() {
        #expect(WeightGoal.weeklyRate([w(0, 86), w(28, 83.6)], on: day(90)) == nil)
    }

    @Test func aNewTargetStartsANewPlan() {
        var old = WeightGoal(kg: 75, by: day(180), setOn: day(0), startKg: 84)
        #expect(old.edited(kg: 75, by: day(200), latest: 80, now: day(60)).setOn == day(0))
        let changed = old.edited(kg: 70, by: day(300), latest: 75, now: day(120))
        #expect(changed.setOn == day(120) && changed.startKg == 75)
        old.setOn = nil
        #expect(old.edited(kg: 75, by: day(200), latest: 80, now: day(60)).setOn == day(60))
    }

    @Test func fasterThanTheBandIsTooFast() {
        #expect(goal.status(latest: 84, rate: -0.9) == .losingFast)
        #expect(goal.status(latest: 84, rate: -0.75) == .onTrack)
    }

    @Test func toGoAndDefaultDate() {
        #expect(goal.toGo(latest: 84) == 9)
        #expect(goal.toGo(latest: 74) == 0)
        let cal = Calendar(identifier: .gregorian)
        let start = cal.date(from: DateComponents(year: 2026, month: 11, day: 30))!
        #expect(WeightGoal.defaultDate(programStart: start, calendar: cal) == cal.date(from: DateComponents(year: 2027, month: 5, day: 30)))
    }

    @Test func theGoalIsSavedWithTheLog() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("body-\(UUID()).json")
        let log = BodyLog(fileURL: url)
        log.setGoal(WeightGoal(kg: 75, by: day(180)))
        #expect(BodyLog(fileURL: url).goal == WeightGoal(kg: 75, by: day(180)))
        log.setGoal(nil)
        #expect(BodyLog(fileURL: url).goal == nil)
    }
}
