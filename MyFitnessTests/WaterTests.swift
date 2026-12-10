import Foundation
import Testing

@Suite("Water logger")
struct WaterTests {
    // MARK: Sizes, goal and reminder

    @Test func startsWithAGlassAndABottle() {
        let plan = WaterPlan.standard
        #expect(plan.sizes.map(\.name) == ["Glass", "Bottle"])
        #expect(plan.sizes.map(\.ml) == [250, 750])
        #expect(plan.goalMl == 3000)
        #expect(plan.reminderOn)
        #expect(plan.reminderHour == 15 && plan.reminderMinute == 0)
    }

    @Test func atMostThreeSizes() {
        var plan = WaterPlan.standard
        let added1 = plan.addSize(name: "Shaker", ml: 600)
        #expect(added1)
        let added2 = plan.addSize(name: "Mug", ml: 300)
        #expect(!added2)
        #expect(plan.sizes.count == 3)
        #expect(!plan.canAddSize)
    }

    @Test func sizesStayBetween50MlAnd2Litres() {
        var plan = WaterPlan(sizes: [], goalMl: nil)
        let added3 = plan.addSize(name: "Sip", ml: 10)
        #expect(added3)
        let added4 = plan.addSize(name: "Jug", ml: 5000)
        #expect(added4)
        #expect(plan.sizes.map(\.ml) == [50, 2000])
    }

    @Test func aSizeNeedsAName() {
        var plan = WaterPlan(sizes: [], goalMl: nil)
        let added5 = plan.addSize(name: "  ", ml: 300)
        #expect(!added5)
        let added6 = plan.addSize(name: " Mug ", ml: 300)
        #expect(added6)
        #expect(plan.sizes.first?.name == "Mug")
    }

    @Test func editingASizeKeepsTheLimits() {
        var plan = WaterPlan.standard
        let id = plan.sizes[1].id
        plan.updateSize(id, name: "Big bottle", ml: 9000)
        #expect(plan.sizes[1].name == "Big bottle")
        #expect(plan.sizes[1].ml == 2000)
        plan.updateSize(id, name: "", ml: 500)           // an empty name keeps the old one
        #expect(plan.sizes[1].name == "Big bottle")
        #expect(plan.sizes[1].ml == 500)
    }

    @Test func theLastSizeCantBeRemoved() {
        var plan = WaterPlan.standard
        plan.removeSize(plan.sizes[0].id)
        #expect(plan.sizes.map(\.name) == ["Bottle"])
        plan.removeSize(plan.sizes[0].id)
        #expect(plan.sizes.map(\.name) == ["Bottle"])
    }

    @Test func goalStepsBy250AndCanBeOff() {
        var plan = WaterPlan.standard
        plan.stepGoal(up: true)
        #expect(plan.goalMl == 3250)
        plan.goalMl = 250
        plan.stepGoal(up: false)
        #expect(plan.goalMl == nil)                      // Off: no ring, just the count
        plan.stepGoal(up: false)
        #expect(plan.goalMl == nil)
        plan.stepGoal(up: true)
        #expect(plan.goalMl == 250)
        plan.goalMl = 6000
        plan.stepGoal(up: true)
        #expect(plan.goalMl == 6000)
    }

    // MARK: Today

    @Test func progressTowardsTheGoal() {
        let day = WaterDay(totalMl: 1750, goalMl: 3000)
        #expect(abs(day.progress - 0.5833) < 0.001)
        #expect(day.toGoMl == 1250)
        #expect(!day.isGoalMet)
    }

    @Test func pastTheGoal() {
        let day = WaterDay(totalMl: 3250, goalMl: 3000)
        #expect(day.progress == 1)
        #expect(day.toGoMl == 0)
        #expect(day.isGoalMet)
    }

    @Test func noGoal() {
        let day = WaterDay(totalMl: 1000, goalMl: nil)
        #expect(day.progress == 0)
        #expect(day.toGoMl == 0)
        #expect(!day.isGoalMet)
    }

    @Test func formatting() {
        #expect(WaterFormat.total(1750) == "1.75 L")
        #expect(WaterFormat.total(2500) == "2.50 L")
        #expect(WaterFormat.total(0) == "0.00 L")
        #expect(WaterFormat.amount(750) == "750 ml")
        #expect(WaterFormat.amount(1000) == "1 L")
        #expect(WaterFormat.amount(1250) == "1.25 L")
        #expect(WaterFormat.amount(1500) == "1.5 L")
        #expect(WaterFormat.amount(3000) == "3 L")
    }

    // MARK: Undo

    @Test func undoLastsFiveSeconds() {
        let at = Date(timeIntervalSince1970: 1_000)
        let undo = WaterUndo(sampleID: UUID(), ml: 750, sizeName: "Bottle", loggedAt: at)
        #expect(undo.canUndo(at: at.addingTimeInterval(4.9)))
        #expect(!undo.canUndo(at: at.addingTimeInterval(5.1)))
        #expect(undo.secondsLeft(at: at.addingTimeInterval(0.2)) == 5)
        #expect(undo.secondsLeft(at: at.addingTimeInterval(4.2)) == 1)
    }

    // MARK: Reminder

    @Test func reminderIDsAreTheirOwn() {
        #expect(WaterPlan.reminderIDPrefix == "water-reminder.")
        #expect(!WaterPlan.reminderIDPrefix.hasPrefix("workout-reminder"))
    }

    // MARK: Week

    @Test func daysTheGoalWasMet() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Europe/London")!
        let mon = cal.date(from: DateComponents(year: 2026, month: 12, day: 7))!
        let tue = cal.date(byAdding: .day, value: 1, to: mon)!
        let totals = [mon: 3100.0, tue: 2000.0]
        #expect(WaterPlan.standard.goalMetDays(totals) == [mon])
        #expect(WaterPlan(sizes: WaterPlan.standard.sizes, goalMl: nil).goalMetDays(totals).isEmpty)
    }

    // MARK: Sync and storage

    @Test func thePlanTravelsToTheWatch() {
        var plan = WaterPlan.standard
        plan.goalMl = 2500
        _ = plan.addSize(name: "Shaker", ml: 600)
        let context = plan.merged(into: ["other": 1])
        #expect(context["other"] as? Int == 1)
        #expect(WaterPlan(message: context) == plan)
        #expect(WaterPlan(message: ["other": 1]) == nil)
    }

    @Test func aDrinkLoggedOnTheWatchTellsThePhone() {
        let at = Date(timeIntervalSince1970: 1_234)
        let logged = WaterLogged(ml: 750, date: at, id: UUID())
        #expect(WaterLogged(message: logged.message) == logged)
        #expect(WaterLogged(message: ["cueSpeech": true]) == nil)
    }

    @Test func settingsAreKept() {
        let defaults = UserDefaults(suiteName: "water-tests-\(UUID())")!
        let settings = WaterSettings(defaults: defaults)
        #expect(settings.plan == .standard)
        var changes = 0
        settings.onChange = { changes += 1 }
        settings.plan.goalMl = 2000
        #expect(changes == 1)
        settings.plan.goalMl = 2000                      // no change, no send
        #expect(changes == 1)
        #expect(WaterSettings(defaults: defaults).plan.goalMl == 2000)
    }

    @Test func settingsFromThePhoneReplaceTheWatchsOwn() {
        let settings = WaterSettings(defaults: UserDefaults(suiteName: "water-tests-\(UUID())")!)
        var plan = WaterPlan.standard
        plan.goalMl = 2750
        settings.apply(message: plan.merged(into: [:]))
        #expect(settings.plan.goalMl == 2750)
        settings.apply(message: [:])                     // a message without it changes nothing
        #expect(settings.plan.goalMl == 2750)
    }

    // MARK: Today's total on the phone (review fixes)

    private static let cal: Calendar = {
        var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Europe/London")!; return c
    }()
    private static func at(_ h: Int, _ m: Int = 0, day: Int = 7) -> Date {
        cal.date(from: DateComponents(year: 2026, month: 12, day: day, hour: h, minute: m))!
    }

    private static let a = UUID(), b = UUID()

    @Test func aDrinkCarriesItsSampleSoTheOtherDeviceCanFindIt() {
        let logged = WaterLogged(ml: -250, date: Date(timeIntervalSince1970: 99), id: Self.a)
        #expect(WaterLogged(message: logged.message) == logged)
    }

    @Test func anotherDevicesDrinkCountsUntilHealthHereHasIt() {
        var pending = WaterPending()
        pending.receive(WaterLogged(ml: 750, date: Self.at(14, 58), id: Self.a), now: Self.at(14, 58), calendar: Self.cal)
        // Health here hasn't synced it yet: it counts on top.
        #expect(pending.adjustment(present: [], now: Self.at(15), calendar: Self.cal) == 750)
        // Synced: Health has it, so it isn't counted twice.
        #expect(pending.adjustment(present: [Self.a], now: Self.at(15), calendar: Self.cal) == 0)
        pending.prune(present: [Self.a], now: Self.at(15), calendar: Self.cal)
        #expect(pending.ids.isEmpty)
    }

    @Test func anUndoOnTheOtherDeviceTakesItsDrinkAway() {
        var pending = WaterPending()
        pending.receive(WaterLogged(ml: 500, date: Self.at(9), id: Self.a), now: Self.at(9), calendar: Self.cal)
        pending.receive(WaterLogged(ml: -500, date: Self.at(9, 1), id: Self.a), now: Self.at(9, 1), calendar: Self.cal)
        #expect(pending.adjustment(present: [], now: Self.at(9, 2), calendar: Self.cal) == 0)
        // An undo of a drink Health here already has: taken off until the deletion syncs.
        pending.receive(WaterLogged(ml: -250, date: Self.at(9, 3), id: Self.b), now: Self.at(9, 3), calendar: Self.cal)
        #expect(pending.adjustment(present: [Self.b], now: Self.at(9, 4), calendar: Self.cal) == -250)
        pending.prune(present: [], now: Self.at(9, 5), calendar: Self.cal)
        #expect(pending.ids.isEmpty)
    }

    @Test func yesterdaysDrinksFromTheOtherDeviceDontCountToday() {
        var pending = WaterPending()
        pending.receive(WaterLogged(ml: 750, date: Self.at(22), id: Self.a), now: Self.at(22), calendar: Self.cal)
        #expect(pending.adjustment(present: [], now: Self.at(8, day: 8), calendar: Self.cal) == 0)
        pending.receive(WaterLogged(ml: 750, date: Self.at(22, day: 6), id: Self.b), now: Self.at(9), calendar: Self.cal)
        #expect(!pending.ids.contains(Self.b))
    }

    private func receive(_ pending: inout WaterPending, _ logged: WaterLogged, now: Date, calendar: Calendar) -> Bool {
        pending.receive(logged, now: now, calendar: calendar)
    }

    @Test func anUndoThatArrivesBeforeItsDrinkKeepsTheDrinkOut() {
        // The drink was queued, the Undo went live and got there first; or the drink came twice.
        var pending = WaterPending()
        #expect(receive(&pending, WaterLogged(ml: -250, date: Self.at(9), id: Self.a), now: Self.at(9), calendar: Self.cal))
        #expect(!receive(&pending, WaterLogged(ml: 250, date: Self.at(9), id: Self.a), now: Self.at(9), calendar: Self.cal))
        pending.prune(present: [], now: Self.at(9, 1), calendar: Self.cal)
        #expect(!receive(&pending, WaterLogged(ml: 250, date: Self.at(9), id: Self.a), now: Self.at(9, 2), calendar: Self.cal))
        #expect(pending.adjustment(present: [], now: Self.at(9, 2), calendar: Self.cal) == 0)
    }

    @Test func theSameDrinkOrUndoTwiceCountsOnce() {
        var pending = WaterPending()
        #expect(receive(&pending, WaterLogged(ml: 250, date: Self.at(9), id: Self.a), now: Self.at(9), calendar: Self.cal))
        #expect(!receive(&pending, WaterLogged(ml: 250, date: Self.at(9), id: Self.a), now: Self.at(9), calendar: Self.cal))
        #expect(pending.adjustment(present: [], now: Self.at(9), calendar: Self.cal) == 250)
        #expect(receive(&pending, WaterLogged(ml: -250, date: Self.at(9), id: Self.b), now: Self.at(9), calendar: Self.cal))
        #expect(!receive(&pending, WaterLogged(ml: -250, date: Self.at(9), id: Self.b), now: Self.at(9), calendar: Self.cal))
        #expect(pending.adjustment(present: [Self.b], now: Self.at(9), calendar: Self.cal) == 0)
    }

    @Test func anUndoThatArrivesDuringARefreshIsntForgotten() {
        var pending = WaterPending()
        // Health was asked about nothing; meanwhile an Undo arrives for a drink Health here has.
        pending.receive(WaterLogged(ml: -250, date: Self.at(9), id: Self.a), now: Self.at(9), calendar: Self.cal)
        pending.prune(present: [], checked: [], now: Self.at(9), calendar: Self.cal)
        #expect(pending.adjustment(present: [Self.a], now: Self.at(9), calendar: Self.cal) == -250)
    }

    @Test func theOtherDevicesDrinksAreKeptWhenTheAppIsRelaunched() throws {
        var pending = WaterPending()
        pending.receive(WaterLogged(ml: 750, date: Self.at(9), id: Self.a), now: Self.at(9), calendar: Self.cal)
        let copy = try JSONDecoder().decode(WaterPending.self, from: JSONEncoder().encode(pending))
        #expect(copy == pending)
    }

    @MainActor @Test func aDuplicateMessageDoesntChangeTheTotal() {
        let tracker = WaterTracker()
        let today = Self.cal.startOfDay(for: Self.at(9))
        _ = tracker.apply(totals: [today: 0], now: Self.at(9), calendar: Self.cal)
        tracker.receive(WaterLogged(ml: 250, date: Self.at(9), id: Self.a), now: Self.at(9), calendar: Self.cal)
        tracker.receive(WaterLogged(ml: 250, date: Self.at(9), id: Self.a), now: Self.at(9), calendar: Self.cal)
        #expect(tracker.todayMl == 250)
    }

    @Test func anUndoCarriesTheDrinksOwnTime() {
        let undo = WaterUndo(sampleID: Self.a, ml: 250, sizeName: "Glass", loggedAt: Self.at(23, 59))
        #expect(undo.message == WaterLogged(ml: -250, date: Self.at(23, 59), id: Self.a))
    }

    @MainActor @Test func aDrinkHereStillCountsAfterOneFromTheOtherDevice() {
        // The bug: a watch drink set a floor that swallowed the next drink logged on the phone.
        let tracker = WaterTracker()
        let today = Self.cal.startOfDay(for: Self.at(14))
        _ = tracker.apply(totals: [today: 1000], now: Self.at(14), calendar: Self.cal)
        tracker.receive(WaterLogged(ml: 250, date: Self.at(14, 1), id: Self.a), now: Self.at(14, 1), calendar: Self.cal)
        #expect(tracker.todayMl == 1250)
        // A phone drink of 250 is in Health here; the watch's isn't yet.
        _ = tracker.apply(totals: [today: 1250], present: [], now: Self.at(14, 2), calendar: Self.cal)
        #expect(tracker.todayMl == 1500)
        // The watch's drink syncs: still 1.5 L, not counted twice.
        _ = tracker.apply(totals: [today: 1500], present: [Self.a], now: Self.at(14, 3), calendar: Self.cal)
        #expect(tracker.todayMl == 1500)
        #expect(tracker.weekTotals[today] == 1500)
    }

    @MainActor @Test func aFailedHealthReadKeepsWhatWasShown() {
        let tracker = WaterTracker()
        let today = Self.cal.startOfDay(for: Self.at(13))
        #expect(tracker.apply(totals: [today: 2000], now: Self.at(13), calendar: Self.cal))
        #expect(tracker.todayMl == 2000)
        // Locked phone: Health can't be read. Nothing goes back to zero, and the caller is told.
        #expect(!tracker.apply(totals: nil, now: Self.at(14), calendar: Self.cal))
        #expect(tracker.todayMl == 2000)
        #expect(tracker.weekTotals[today] == 2000)
    }

    @MainActor @Test func theTrackerAddsAWatchDrinkAndKeepsItThroughAStaleRead() {
        let tracker = WaterTracker()
        let today = Self.cal.startOfDay(for: Self.at(14))
        _ = tracker.apply(totals: [today: 1200], now: Self.at(14), calendar: Self.cal)
        tracker.receive(WaterLogged(ml: 750, date: Self.at(14, 58), id: Self.a), now: Self.at(14, 58), calendar: Self.cal)
        #expect(tracker.todayMl == 1950)
        _ = tracker.apply(totals: [today: 1200], now: Self.at(14, 59), calendar: Self.cal)
        #expect(tracker.todayMl == 1950)
        #expect(tracker.weekTotals[today] == 1950)
    }
}
