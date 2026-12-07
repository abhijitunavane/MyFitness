import HealthKit
import OSLog

private let waterLog = Logger(subsystem: "com.abhicodes.myfitness", category: "water")

/// Water lives in the Health app only: each drink is a Water sample, and today's total is
/// read back from Health, so drinks logged in other apps count too.
@MainActor
enum WaterHealth {
    private static let store = HKHealthStore()
    private static let type = HKQuantityType(.dietaryWater)
    private static let unit = HKUnit.literUnit(with: .milli)

    static func authorize() async -> Bool {
        guard HKHealthStore.isHealthDataAvailable() else { return false }
        do {
            try await store.requestAuthorization(toShare: [type], read: [type])
            return true
        } catch {
            waterLog.error("Water authorization failed: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }

    /// Saves a drink; returns its sample's ID (for Undo), or nil if Health refused.
    static func log(ml: Int, at date: Date = Date()) async -> UUID? {
        guard await authorize() else { return nil }
        let sample = HKQuantitySample(type: type, quantity: HKQuantity(unit: unit, doubleValue: Double(ml)),
                                      start: date, end: date)
        do {
            try await store.save(sample)
            return sample.uuid
        } catch {
            waterLog.error("Saving water failed: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    static func delete(_ id: UUID) async {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        do {
            _ = try await store.deleteObjects(of: type, predicate: HKQuery.predicateForObject(with: id))
        } catch {
            waterLog.error("Deleting water failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Millilitres per day (keyed by start of day) from `from` until now; nil if Health couldn't
    /// be read (for example while the phone is locked), which is not the same as no water.
    static func dailyTotals(from: Date, calendar: Calendar = .current) async -> [Date: Double]? {
        guard await authorize() else { return nil }
        let start = calendar.startOfDay(for: from)
        let descriptor = HKStatisticsCollectionQueryDescriptor(
            predicate: .quantitySample(type: type, predicate: HKQuery.predicateForSamples(withStart: start, end: nil)),
            options: .cumulativeSum, anchorDate: start, intervalComponents: DateComponents(day: 1))
        do {
            let collection = try await descriptor.result(for: store)
            var totals: [Date: Double] = [:]
            collection.enumerateStatistics(from: start, to: Date()) { stats, _ in
                if let sum = stats.sumQuantity() {
                    totals[calendar.startOfDay(for: stats.startDate)] = sum.doubleValue(for: unit)
                }
            }
            return totals
        } catch {
            waterLog.error("Reading water failed: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    /// When the latest drink today was: .some(nil) if none, nil if Health couldn't be read.
    static func lastDrinkToday(calendar: Calendar = .current) async -> Date?? {
        guard await authorize() else { return nil }
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: type, predicate: HKQuery.predicateForSamples(
                withStart: calendar.startOfDay(for: Date()), end: nil))],
            sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)], limit: 1)
        do {
            return .some(try await descriptor.result(for: store).first?.startDate)
        } catch {
            return nil
        }
    }
}

/// Today's water for the screens, and the one drink that can still be undone.
@MainActor
final class WaterTracker: ObservableObject {
    static let shared = WaterTracker()

    @Published private(set) var todayMl: Double = 0 {
        didSet { WaterWidgetState.publish(totalMl: todayMl, plan: WaterSettings.shared.plan) }
    }
    @Published private(set) var lastDrink: Date?
    /// The last 7 days' totals, for the week row's "goal met" dots.
    @Published private(set) var weekTotals: [Date: Double] = [:]
    @Published private(set) var undo: WaterUndo?

    /// After a drink is saved, or undone (a negative amount). The phone reschedules its reminder;
    /// the watch tells the phone.
    var onChange: ((WaterLogged) -> Void)?

    var day: WaterDay { WaterDay(totalMl: todayMl, goalMl: WaterSettings.shared.plan.goalMl) }

    /// The least today can be after drinks the watch reported that Health here hasn't synced yet.
    private var floor: WaterTodayFloor?

    /// Re-reads Health. Returns false if it couldn't be read; what's shown is then kept as it was.
    @discardableResult
    func refresh() async -> Bool {
        let calendar = Calendar.current
        let weekAgo = calendar.date(byAdding: .day, value: -6, to: Date()) ?? Date()
        let totals = await WaterHealth.dailyTotals(from: weekAgo)
        guard apply(totals: totals) else { return false }
        if case .some(let last) = await WaterHealth.lastDrinkToday() {
            // A watch drink Health hasn't synced yet may be later than Health's latest.
            let unsynced = floor.map { calendar.isDateInToday($0.day) } == true ? lastDrink : nil
            lastDrink = [last, unsynced].compactMap { $0 }.max()
        }
        return true
    }

    /// Takes in a Health read: nil (failed) changes nothing and returns false.
    @discardableResult
    func apply(totals: [Date: Double]?, now: Date = Date(), calendar: Calendar = .current) -> Bool {
        guard var totals else { return false }
        let today = calendar.startOfDay(for: now)
        let todayTotal = floor?.total(healthMl: totals[today] ?? 0, now: now, calendar: calendar) ?? totals[today] ?? 0
        if todayTotal > 0 { totals[today] = todayTotal }
        weekTotals = totals
        todayMl = todayTotal
        return true
    }

    /// A drink logged on the watch: counts here at once, before Health sync brings its sample.
    func receiveFromWatch(_ logged: WaterLogged, now: Date = Date(), calendar: Calendar = .current) {
        floor = WaterTodayFloor.after(logged, shownMl: todayMl, previous: floor, now: now, calendar: calendar)
        guard calendar.isDate(logged.date, inSameDayAs: now) else { return }
        todayMl = max(0, todayMl + Double(logged.ml))
        weekTotals[calendar.startOfDay(for: now)] = todayMl
        if logged.ml > 0 { lastDrink = logged.date }
    }

    /// Saves one drink of `size` to Health. Shows at once; Health confirms it.
    func log(_ size: WaterSize) async {
        let now = Date()
        todayMl += Double(size.ml)
        lastDrink = now
        guard let id = await WaterHealth.log(ml: size.ml, at: now) else {
            todayMl -= Double(size.ml)
            return
        }
        undo = WaterUndo(sampleID: id, ml: size.ml, sizeName: size.name, loggedAt: now)
        onChange?(WaterLogged(ml: size.ml, date: now))
        await refresh()
    }

    func undoLast() async {
        guard let u = undo, u.canUndo(at: Date()) else { return }
        undo = nil
        todayMl = max(0, todayMl - Double(u.ml))
        await WaterHealth.delete(u.sampleID)
        onChange?(WaterLogged(ml: -u.ml, date: Date()))
        await refresh()
    }

    /// Hides the Undo button once its time is up.
    func expireUndo(at now: Date = Date()) {
        if let u = undo, !u.canUndo(at: now) { undo = nil }
    }
}
