import Foundation
import Testing

@Suite("Routine in order (rotation)")
struct RotationTests {
    private var cal: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Kolkata")!
        return c
    }
    private func date(_ d: Int, hour: Int = 9) -> Date { cal.date(from: DateComponents(year: 2026, month: 12, day: d, hour: hour))! }
    private let a = PlannedWorkout.video(PlannedWorkout.bodyweightHIIT)
    private let b = PlannedWorkout.video(PlannedWorkout.dumbbellHIIT)
    private var order: [PlannedWorkout] { [a, b, .briskWalk, .easyWalkOrRest] }
    private func record(_ d: Int, kind: WorkoutRecord.Kind = .video) -> WorkoutRecord {
        WorkoutRecord(id: UUID(), kind: kind, videoID: kind == .walk ? nil : "x", title: "T", start: date(d), duration: 1800,
                      exercisesDone: nil, exerciseCount: nil, activeEnergy: nil, averageHeartRate: nil, dumbbellKg: nil)
    }
    private func program(_ anchor: RotationAnchor?) -> Program {
        var p = Program(start: date(7, hour: 0), calendar: cal)
        p.routine.mode = .inOrder
        p.routine.order = order
        p.routine.anchor = anchor
        return p
    }

    @Test func aMissedDayMovesToTheNext() {
        // Mon 7: A done. Tue 8: B missed. Wed 9 (today): B is still waiting.
        let anchor = Rotation.anchor(order: order, records: [record(7)], from: date(7, hour: 0), today: date(9), calendar: cal)
        #expect(anchor == RotationAnchor(day: cal.startOfDay(for: date(9)), index: 1))
        let p = program(anchor)
        #expect(p.plan(on: date(9)) == b)
        #expect(p.plan(on: date(10)) == .briskWalk)
        #expect(p.plan(on: date(12)) == a)            // wraps round
    }

    @Test func aWalkStepTakesAnyWorkoutAndARestStepPassesByItself() {
        // 7: A, 8: B, 9: walk, 10: rest (nothing), 11: today.
        let records = [record(7), record(8), record(9, kind: .walk)]
        let anchor = Rotation.anchor(order: order, records: records, from: date(7, hour: 0), today: date(11), calendar: cal)
        #expect(anchor.index == 0)
    }

    @Test func aWalkDoesntCountForAVideoStep() {
        let anchor = Rotation.anchor(order: order, records: [record(7, kind: .walk)], from: date(7, hour: 0), today: date(8), calendar: cal)
        #expect(anchor.index == 0)
    }

    @Test func todaysWorkoutDoesntMoveTodaysPlan() {
        let anchor = Rotation.anchor(order: order, records: [record(7), record(8)], from: date(7, hour: 0), today: date(8, hour: 20), calendar: cal)
        #expect(program(anchor).plan(on: date(8)) == b)
    }

    @Test func weekdayModeIsUnchanged() {
        var p = program(nil)
        p.routine.mode = .byWeekday
        #expect(p.plan(on: date(12)) == .briskWalk)   // Saturday
    }

    @Test func withoutAnAnchorItStartsAtTheProgramStart() {
        #expect(program(nil).plan(on: date(9)) == .briskWalk)   // 7 → A, 8 → B, 9 → walk
    }

    @Test func oldRoutinesDecodeAsByWeekday() throws {
        let old = try JSONEncoder().encode(["days": ["rest", "rest", "rest", "rest", "rest", "brisk", "rest"]])
        let r = try JSONDecoder().decode(WeeklyRoutine.self, from: old)
        #expect(r.mode == .byWeekday)
        #expect(r.order == r.days)
        let round = try JSONDecoder().decode(WeeklyRoutine.self, from: JSONEncoder().encode(program(RotationAnchor(day: date(7), index: 2)).routine))
        #expect(round.mode == .inOrder && round.anchor?.index == 2 && round.order == order)
    }

    @Test func startingFromAChosenStepAndRefreshingFromTheLog() {
        let settings = PlanSettings(defaults: UserDefaults(suiteName: "plan-\(UUID())")!)
        var changes = 0
        settings.onChange = { changes += 1 }
        settings.routine.order = order
        settings.useOrder(true, next: 1, today: date(7), calendar: cal)          // B next, from Mon 7
        #expect(settings.routine.mode == .inOrder)
        #expect(settings.routine.rotationStart == RotationAnchor(day: cal.startOfDay(for: date(7)), index: 1))
        settings.refreshRotation(records: [record(7)], today: date(9), calendar: cal)   // B done on 7, nothing on 8
        #expect(settings.routine.anchor == RotationAnchor(day: cal.startOfDay(for: date(9)), index: 2))
        let before = changes
        settings.refreshRotation(records: [record(7)], today: date(9, hour: 20), calendar: cal)
        #expect(changes == before)                                              // nothing new: nothing sent
        settings.useOrder(false, next: 0, today: date(9), calendar: cal)
        #expect(settings.routine.mode == .byWeekday)
    }

    @Test func editingTheOrderKeepsTheSameStepNextByPosition() {
        // [A, B, A, B, A, walk, rest] with step 5 (the third A) next; delete step 1.
        #expect(Rotation.follow(next: 4, count: 7) { $0.remove(atOffsets: [0]) } == 3)
        #expect(Rotation.follow(next: 4, count: 7) { $0.move(fromOffsets: [4], toOffset: 0) } == 0)
        #expect(Rotation.follow(next: 4, count: 7) { $0.append(7) } == 4)
        #expect(Rotation.follow(next: 4, count: 7) { $0.remove(atOffsets: [4]) } == 4)   // removed: what moved into its place
    }

    @Test func switchingBackToWeekdaysForgetsThePosition() {
        let settings = PlanSettings(defaults: UserDefaults(suiteName: "plan-\(UUID())")!)
        settings.useOrder(true, next: 1, today: date(7), calendar: cal)
        settings.useOrder(false, next: 0, today: date(7), calendar: cal)
        #expect(settings.routine.anchor == nil && settings.routine.rotationStart == nil)
        #expect(settings.routine == .standard)
    }

    @Test func choosingNextAfterTrainingTodayMeansTomorrow() {
        let settings = PlanSettings(defaults: UserDefaults(suiteName: "plan-\(UUID())")!)
        settings.routine.order = order
        settings.useOrder(true, next: 1, today: date(7, hour: 20), trainedToday: true, calendar: cal)
        settings.refreshRotation(records: [record(7)], today: date(8), calendar: cal)
        var p = Program(start: date(7, hour: 0), calendar: cal)
        p.routine = settings.routine
        #expect(p.plan(on: date(8)) == b)
    }

    @Test func pastDaysReplayTheLogForStreaks() {
        // [A, rest]: A missed on 8 and 9, so 8 and 9 were A days (missed), not a rest day.
        var p = Program(start: date(7, hour: 0), calendar: cal)
        p.routine.mode = .inOrder
        p.routine.order = [a, .easyWalkOrRest]
        p.routine.rotationStart = RotationAnchor(day: cal.startOfDay(for: date(7)), index: 0)
        let records = [record(7)]
        p.routine.anchor = Rotation.anchor(order: p.routine.order, records: records, from: date(7, hour: 0), today: date(10), calendar: cal)
        let past = p.pastPlans(records, through: date(10))
        #expect(past[cal.startOfDay(for: date(8))] == .easyWalkOrRest)     // the rest after A on 7
        #expect(past[cal.startOfDay(for: date(9))] == a)
        #expect(p.streak(records, today: date(10)) == 0)
    }

    @Test func stepsMatchTheAnchorForEveryDay() {
        let start = RotationAnchor(day: date(1, hour: 0), index: 1)
        let records = [record(1), record(2, kind: .walk), record(4), record(6)]
        let steps = Rotation.steps(order: order, records: records, from: start, until: date(12), calendar: cal)
        for d in 1..<12 {
            let a = Rotation.anchor(order: order, records: records, from: start.day, startIndex: 1, today: date(d), calendar: cal)
            #expect(steps[cal.startOfDay(for: date(d))] == order[a.index])
        }
        #expect(steps.count == 11)
    }

    @Test func todaysStepCountsAsDoneOnlyWhenItWouldAdvance() {
        var r = WeeklyRoutine.standard
        r.mode = .inOrder
        r.anchor = RotationAnchor(day: cal.startOfDay(for: date(7)), index: 0)      // a video step
        #expect(Rotation.next(r, records: [record(7, kind: .walk)], today: date(7, hour: 20), calendar: cal) == .init(index: 0, tomorrow: false))
        #expect(Rotation.next(r, records: [record(7)], today: date(7, hour: 20), calendar: cal) == .init(index: 1, tomorrow: true))
        r.anchor = RotationAnchor(day: cal.startOfDay(for: date(8)), index: 3)      // chosen for tomorrow
        #expect(Rotation.next(r, records: [record(7)], today: date(7, hour: 21), calendar: cal) == .init(index: 3, tomorrow: true))
        r.anchor = RotationAnchor(day: cal.startOfDay(for: date(5)), index: 0)      // anchor two days old
        #expect(Rotation.next(r, records: [record(5), record(6)], today: date(7), calendar: cal) == .init(index: 2, tomorrow: false))
    }

    @Test func choosingANewNextKeepsTheReplayedPast() {
        let settings = PlanSettings(defaults: UserDefaults(suiteName: "plan-\(UUID())")!)
        settings.routine.order = [a, .easyWalkOrRest]
        settings.useOrder(true, next: 0, today: date(7), calendar: cal)
        let records = [record(7)]
        // 8 = rest after A, 9 and 10 = A missed. On 11 the user reorders: the past stays as it was.
        settings.useOrder(true, next: 1, today: date(11), records: records, calendar: cal)
        var p = Program(start: date(7, hour: 0), calendar: cal)
        p.routine = settings.routine
        let past = p.pastPlans(records, through: date(11))
        #expect(past[cal.startOfDay(for: date(9))] == a && past[cal.startOfDay(for: date(10))] == a)
        #expect(past[cal.startOfDay(for: date(8))] == .easyWalkOrRest)
    }
}
