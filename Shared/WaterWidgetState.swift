import Foundation
#if canImport(WidgetKit)
import WidgetKit
#endif

/// What the water widgets show. The app saves it in the App Group whenever today's total or the
/// settings change; the widgets only read it (they never read Health themselves).
struct WaterWidgetState: Codable, Equatable {
    static let appGroup = "group.com.abhicodes.myfitness"
    /// The water widget's kind, on the iPhone and the watch.
    static let kind = "com.abhicodes.myfitness.water"
    private static let key = "water.widget"

    /// The day `totalMl` belongs to (its start).
    var day: Date
    var totalMl: Double
    var goalMl: Int?
    var sizes: [WaterSize]

    /// The App Group's defaults; nil if the group isn't available (then nothing is shared).
    static var shared: UserDefaults? { UserDefaults(suiteName: appGroup) }

    static func load(from defaults: UserDefaults) -> WaterWidgetState {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(WaterWidgetState.self, from: $0) }
            ?? WaterWidgetState(day: .distantPast, totalMl: 0, goalMl: WaterPlan.standard.goalMl, sizes: WaterPlan.standard.sizes)
    }

    func save(to defaults: UserDefaults) {
        defaults.set(try? JSONEncoder().encode(self), forKey: Self.key)
    }

    /// Today as of `now`: a total saved on an earlier day counts as nothing yet.
    func day(at now: Date, calendar: Calendar = .current) -> WaterDay {
        WaterDay(totalMl: calendar.isDate(day, inSameDayAs: now) ? totalMl : 0, goalMl: goalMl)
    }

    /// "1.75"
    func totalText(at now: Date, calendar: Calendar = .current) -> String {
        String(format: "%.2f", day(at: now, calendar: calendar).totalMl / 1000)
    }

    /// "/ 3 L", or "today" without a goal.
    var goalText: String { goalMl.map { "/ " + WaterFormat.amount($0) } ?? "today" }

    /// Litres to one decimal for the small lock-screen ring: "1.8", "3", "0".
    func shortText(at now: Date, calendar: Calendar = .current) -> String {
        let tenths = (day(at: now, calendar: calendar).totalMl / 100).rounded()
        return tenths.truncatingRemainder(dividingBy: 10) == 0 ? "\(Int(tenths / 10))" : String(format: "%.1f", tenths / 10)
    }

    /// The medium widget's two buttons.
    var buttonSizes: [WaterSize] { Array(sizes.prefix(2)) }

    /// Saves today's total (and the settings) for the widgets and asks them to redraw.
    static func publish(totalMl: Double, plan: WaterPlan, now: Date = Date()) {
        guard let defaults = shared, save(totalMl: totalMl, plan: plan, now: now, to: defaults) else { return }
        reload()
    }

    /// New sizes or a new goal: the saved total and its day stay as they are (Health may not have
    /// been read yet, so the tracker's total could still be 0).
    static func publish(plan: WaterPlan) {
        guard let defaults = shared, save(plan: plan, to: defaults) else { return }
        reload()
    }

    /// Saves today's total; true if anything changed.
    @discardableResult
    static func save(totalMl: Double, plan: WaterPlan, now: Date, to defaults: UserDefaults) -> Bool {
        let state = WaterWidgetState(day: Calendar.current.startOfDay(for: now), totalMl: totalMl,
                                     goalMl: plan.goalMl, sizes: plan.sizes)
        guard load(from: defaults) != state else { return false }
        state.save(to: defaults)
        return true
    }

    /// Saves new settings, keeping the total; true if anything changed.
    @discardableResult
    static func save(plan: WaterPlan, to defaults: UserDefaults) -> Bool {
        var state = load(from: defaults)
        guard state.goalMl != plan.goalMl || state.sizes != plan.sizes else { return false }
        state.goalMl = plan.goalMl
        state.sizes = plan.sizes
        state.save(to: defaults)
        return true
    }

    private static func reload() {
        #if canImport(WidgetKit)
        WidgetCenter.shared.reloadTimelines(ofKind: kind)
        #endif
    }
}
