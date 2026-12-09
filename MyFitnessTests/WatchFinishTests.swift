import Foundation
import Testing

@Suite("Watch: done today, ending at the end")
struct WatchFinishTests {
    private var cal: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Kolkata")!
        return c
    }

    private func at(_ day: Int, _ hour: Int) -> Date {
        cal.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour))!
    }

    // MARK: The complication knows today's workout is done

    @Test func aWorkoutMarksItsDayDone() {
        let defaults = UserDefaults(suiteName: "done-\(UUID())")!
        let done = DoneDays(defaults: defaults)
        #expect(!done.isDone(on: at(9, 20), calendar: cal))
        done.markDone(at(9, 7), calendar: cal)
        #expect(done.isDone(on: at(9, 23), calendar: cal))
        #expect(!done.isDone(on: at(10, 0), calendar: cal))
        #expect(DoneDays(defaults: defaults).isDone(on: at(9, 12), calendar: cal))   // kept
    }

    @Test func keepsOnlyTheLastTwoWeeks() {
        let defaults = UserDefaults(suiteName: "done-\(UUID())")!
        let done = DoneDays(defaults: defaults)
        for day in 1...20 { done.markDone(at(day, 7), calendar: cal) }
        #expect(done.days.count == 14)
        #expect(done.isDone(on: at(20, 9), calendar: cal))
        #expect(!done.isDone(on: at(1, 9), calendar: cal))
    }

    /// Done today: the complication says so and shows what's next instead.
    @Test func complicationTextOnceDone() {
        let line = DoneDays.complicationLine(done: true, tomorrow: "Standing HIIT")
        #expect(line == "Done · Tomorrow: Standing HIIT")
        #expect(DoneDays.complicationLine(done: false, tomorrow: "Standing HIIT") == nil)
    }

    // MARK: A finished video ends the watch's workout by itself

    private func step(_ ender: inout FinishedWorkoutEnder, finished: Bool, at date: Date) -> Bool {
        ender.shouldEnd(finished: finished, at: date)
    }

    @Test func endsAFewSecondsAfterTheLastExercise() {
        var ender = FinishedWorkoutEnder(grace: 5)
        let t = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(!step(&ender, finished: false, at: t))
        #expect(!step(&ender, finished: true, at: t))                       // "done" tap plays first
        #expect(!step(&ender, finished: true, at: t.addingTimeInterval(4)))
        #expect(step(&ender, finished: true, at: t.addingTimeInterval(5)))
        #expect(!step(&ender, finished: true, at: t.addingTimeInterval(6)))  // only once
    }

    @Test func seekingBackFromTheEndStartsTheWaitAgain() {
        var ender = FinishedWorkoutEnder(grace: 5)
        let t = Date(timeIntervalSince1970: 1_800_000_000)
        _ = ender.shouldEnd(finished: true, at: t)
        #expect(!step(&ender, finished: false, at: t.addingTimeInterval(3)))  // went back with the crown
        #expect(!step(&ender, finished: true, at: t.addingTimeInterval(6)))
        #expect(step(&ender, finished: true, at: t.addingTimeInterval(11)))
    }

    // MARK: The phone missed the End: ask again

    @Test func asksThePhoneAgainWhileItStillSendsTheEndedWorkout() {
        var ended = EndedWorkouts()
        let id = UUID()
        ended.markEnded(id)
        var resend = EndResender(interval: 5)
        let t = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(ask(&resend, ended, id: id, finished: true, at: t))
        #expect(!ask(&resend, ended, id: id, finished: true, at: t.addingTimeInterval(2)))    // not too often
        #expect(ask(&resend, ended, id: id, finished: true, at: t.addingTimeInterval(5)))
        #expect(!ask(&resend, ended, id: id, finished: false, at: t.addingTimeInterval(20)))  // phone seeked back: leave it
        #expect(!ask(&resend, ended, id: UUID(), finished: true, at: t.addingTimeInterval(30)))  // a new workout
    }

    @Test func asksAgainMidVideoWhenTheWatchEndedItOnPurpose() {
        var ended = EndedWorkouts()
        let id = UUID()
        ended.markEnded(id)
        var resend = EndResender(interval: 5)
        let t = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(!ask(&resend, ended, id: id, finished: false, at: t))
        resend.endedOnWatch(id)
        #expect(ask(&resend, ended, id: id, finished: false, at: t.addingTimeInterval(1)))
    }

    private func ask(_ r: inout EndResender, _ ended: EndedWorkouts, id: UUID, finished: Bool, at date: Date) -> Bool {
        r.shouldAsk(workoutID: id, ended: ended, finished: finished, at: date)
    }
}

@Suite("Watch: still working out?")
struct StillWorkingOutTests {
    private let t = Date(timeIntervalSince1970: 1_800_000_000)
    private func step(_ c: inout IdleCheck, playing: Bool, after s: TimeInterval) -> IdleCheck.Action {
        c.update(isPlaying: playing, at: t.addingTimeInterval(s))
    }

    @Test func asksAfterTenMinutesPausedOnce() {
        var c = IdleCheck()
        #expect(step(&c, playing: true, after: 0) == .none)
        #expect(step(&c, playing: false, after: 10) == .none)
        #expect(step(&c, playing: false, after: 609) == .none)
        #expect(step(&c, playing: false, after: 610) == .ask)
        #expect(step(&c, playing: false, after: 611) == .none)
        #expect(c.isAsking)
    }

    @Test func playingAgainClearsIt() {
        var c = IdleCheck()
        _ = step(&c, playing: false, after: 0)
        _ = step(&c, playing: false, after: 600)
        #expect(step(&c, playing: true, after: 700) == .none)
        #expect(!c.isAsking)
        _ = step(&c, playing: false, after: 800)
        #expect(step(&c, playing: false, after: 1300) == .none)       // a new pause counts from 800
        #expect(step(&c, playing: false, after: 1400) == .ask)
    }

    @Test func keepGoingAsksAgainTenMinutesLater() {
        var c = IdleCheck()
        _ = step(&c, playing: false, after: 0)
        _ = step(&c, playing: false, after: 600)
        c.keepGoing(at: t.addingTimeInterval(650))
        #expect(!c.isAsking)
        #expect(step(&c, playing: false, after: 1249) == .none)
        #expect(step(&c, playing: false, after: 1250) == .ask)
    }

    @Test func noAnswerInTwentyMinutesEndsIt() {
        var c = IdleCheck()
        _ = step(&c, playing: false, after: 0)
        _ = step(&c, playing: false, after: 600)
        #expect(step(&c, playing: false, after: 1799) == .none)
        #expect(step(&c, playing: false, after: 1800) == .end)
        #expect(step(&c, playing: false, after: 1801) == .none)
    }
}
