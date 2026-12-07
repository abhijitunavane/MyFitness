import Foundation
import Testing
@testable import MyFitness

/// What the water widgets show: the app saves today's total, goal and sizes where its widgets can
/// read them (the App Group), and the widgets never read Health themselves.
@Suite("Water widgets")
struct WaterWidgetTests {
    private let calendar = Calendar(identifier: .gregorian)
    private let noon = Date(timeIntervalSinceReferenceDate: 818_000_000)     // a fixed day, midday

    private func state(ml: Double = 1750, goal: Int? = 3000) -> WaterWidgetState {
        WaterWidgetState(day: calendar.startOfDay(for: noon), totalMl: ml, goalMl: goal,
                         sizes: [WaterSize(name: "Glass", ml: 250), WaterSize(name: "Bottle", ml: 750)])
    }

    private func defaults() -> UserDefaults {
        let d = UserDefaults(suiteName: "water-widget-tests-\(UUID().uuidString)")!
        return d
    }

    @Test func savesAndReadsBack() {
        let d = defaults()
        let s = state()
        s.save(to: d)
        #expect(WaterWidgetState.load(from: d) == s)
    }

    @Test func nothingSavedYetIsAnEmptyDayWithTheStandardPlan() {
        let s = WaterWidgetState.load(from: defaults())
        #expect(s.totalMl == 0)
        #expect(s.goalMl == WaterPlan.standard.goalMl)
        #expect(s.sizes.map(\.ml) == [250, 750])
    }

    @Test func aNewDayStartsFromNothing() {
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: noon)!
        #expect(state().day(at: noon, calendar: calendar).totalMl == 1750)
        #expect(state().day(at: tomorrow, calendar: calendar).totalMl == 0)
        #expect(state().day(at: tomorrow, calendar: calendar).goalMl == 3000)
    }

    @Test func showsTheTotalAgainstTheGoal() {
        #expect(state().totalText(at: noon, calendar: calendar) == "1.75")
        #expect(state().goalText == "/ 3 L")
        #expect(state(goal: nil).goalText == "today")
        #expect(state().day(at: noon, calendar: calendar).progress == 1750.0 / 3000)
    }

    @Test func theLockScreenRingShowsOneDecimal() {
        #expect(state().shortText(at: noon, calendar: calendar) == "1.8")
        #expect(state(ml: 0).shortText(at: noon, calendar: calendar) == "0")
        #expect(state(ml: 3250).shortText(at: noon, calendar: calendar) == "3.3")
    }

    @Test func theButtonsUseTheFirstTwoSizes() {
        var s = state()
        s.sizes.append(WaterSize(name: "Mug", ml: 300))
        #expect(s.buttonSizes.map(\.name) == ["Glass", "Bottle"])
        #expect(s.sizes.firstIndex { $0.name == "Mug" } == 2)
    }

    @Test func savingTodaysTotalStampsTodayAndSaysWhetherAnythingChanged() {
        let d = defaults()
        #expect(WaterWidgetState.save(totalMl: 500, plan: .standard, now: noon, to: d))
        #expect(!WaterWidgetState.save(totalMl: 500, plan: .standard, now: noon, to: d))   // no redraw needed
        let saved = WaterWidgetState.load(from: d)
        #expect(saved.day == Calendar.current.startOfDay(for: noon))
        #expect(saved.totalMl == 500)
    }

    @Test func newSettingsKeepTheSavedTotal() {
        // A new goal can arrive before Health has been read: it mustn't write 0 over the total.
        let d = defaults()
        WaterWidgetState.save(totalMl: 1750, plan: .standard, now: noon, to: d)
        var plan = WaterPlan.standard
        plan.goalMl = 2500
        #expect(WaterWidgetState.save(plan: plan, to: d))
        let saved = WaterWidgetState.load(from: d)
        #expect(saved.totalMl == 1750)
        #expect(saved.goalMl == 2500)
        #expect(saved.day == Calendar.current.startOfDay(for: noon))
    }

    @Test func theIntentFindsItsSizeByIndex() {
        let plan = WaterPlan.standard
        #expect(LogWaterIntent.size(at: 1, in: plan)?.ml == 750)
        #expect(LogWaterIntent.size(at: 5, in: plan) == nil)
        #expect(LogWaterIntent.size(at: -1, in: plan) == nil)
    }
}

@Suite("Watch links")
struct WatchLinkTests {
    @Test func theWaterComplicationOpensWater() {
        #expect(WatchLink.opensWater(WatchLink.water))
        #expect(!WatchLink.opensWater(URL(string: "myfitness://today")!))
        #expect(!WatchLink.opensWater(URL(string: "https://water")!))
    }
}
