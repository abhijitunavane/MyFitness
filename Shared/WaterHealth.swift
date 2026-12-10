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

    /// Which of `ids` are Water samples in Health here (another device's drinks arrive by Health
    /// sync); nil if Health couldn't be read.
    static func present(_ ids: Set<UUID>) async -> Set<UUID>? {
        guard !ids.isEmpty else { return [] }
        guard await authorize() else { return nil }
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: type, predicate: HKQuery.predicateForObjects(with: ids))],
            sortDescriptors: [])
        do {
            return Set(try await descriptor.result(for: store).map(\.uuid))
        } catch {
            waterLog.error("Reading water samples failed: \(error.localizedDescription, privacy: .public)")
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
    static let shared = WaterTracker(defaults: .standard)
    private static let pendingKey = "water.pending"
    private let defaults: UserDefaults?

    /// `defaults` keeps the other device's unsynced drinks across relaunches; nil keeps nothing.
    init(defaults: UserDefaults? = nil) {
        self.defaults = defaults
        pending = defaults?.data(forKey: Self.pendingKey)
            .flatMap { try? JSONDecoder().decode(WaterPending.self, from: $0) } ?? WaterPending()
    }

    @Published private(set) var todayMl: Double = 0 {
        didSet { WaterWidgetState.publish(totalMl: todayMl, plan: WaterSettings.shared.plan) }
    }
    @Published private(set) var lastDrink: Date?
    /// The last 7 days' totals, for the week row's "goal met" dots.
    @Published private(set) var weekTotals: [Date: Double] = [:]
    @Published private(set) var undo: WaterUndo?

    /// After a drink is saved, or undone (a negative amount). Each device tells the other; the
    /// phone also re-plans its reminders.
    var onChange: ((WaterLogged) -> Void)?

    var day: WaterDay { WaterDay(totalMl: todayMl, goalMl: WaterSettings.shared.plan.goalMl) }

    /// The other device's drinks and Undos that Health here may not have synced yet.
    private var pending: WaterPending {
        didSet {
            guard pending != oldValue, let defaults else { return }
            defaults.set(try? JSONEncoder().encode(pending), forKey: Self.pendingKey)
        }
    }

    /// Re-reads Health. Returns false if it couldn't be read; what's shown is then kept as it was.
    @discardableResult
    func refresh() async -> Bool {
        let calendar = Calendar.current
        let weekAgo = calendar.date(byAdding: .day, value: -6, to: Date()) ?? Date()
        // Which pending drinks Health has, read before the totals: a sync landing in between can
        // then only count a drink twice for a moment, never lose it. Again if one arrived meanwhile.
        var present: Set<UUID> = []
        var asked: Set<UUID> = []
        var totals: [Date: Double]?
        for _ in 0..<3 {
            asked = pending.ids
            guard let found = await WaterHealth.present(asked) else { return false }
            present = found
            totals = await WaterHealth.dailyTotals(from: weekAgo)
            if pending.ids.isSubset(of: asked) { break }
        }
        // The other device's latest drink may not have reached Health here yet.
        let unsynced = pending.latestUnsynced(present: present)
        guard apply(totals: totals, present: present, checked: asked) else { return false }
        if case .some(let last) = await WaterHealth.lastDrinkToday() {
            lastDrink = [last, unsynced].compactMap { $0 }.filter { calendar.isDateInToday($0) }.max()
        }
        return true
    }

    /// Takes in a Health read: nil (failed) changes nothing and returns false. `present` is which
    /// of the other device's pending drinks Health here already has, of those `checked`.
    @discardableResult
    func apply(totals: [Date: Double]?, present: Set<UUID> = [], checked: Set<UUID>? = nil,
               now: Date = Date(), calendar: Calendar = .current) -> Bool {
        guard var totals else { return false }
        let today = calendar.startOfDay(for: now)
        let todayTotal = max(0, (totals[today] ?? 0) + pending.adjustment(present: present, now: now, calendar: calendar))
        pending.prune(present: present, checked: checked, now: now, calendar: calendar)
        if todayTotal > 0 { totals[today] = todayTotal }
        weekTotals = totals
        todayMl = todayTotal
        return true
    }

    /// A drink or Undo on the other device: counts here at once, before Health sync brings it.
    /// Call `refresh()` after it, which settles it against Health.
    /// Returns false if it was already counted (sent again in a catch-up batch) or isn't today's.
    @discardableResult
    func receive(_ logged: WaterLogged, now: Date = Date(), calendar: Calendar = .current) -> Bool {
        guard calendar.isDate(logged.date, inSameDayAs: now),
              pending.receive(logged, now: now, calendar: calendar) else { return false }
        todayMl = max(0, todayMl + Double(logged.ml))
        weekTotals[calendar.startOfDay(for: now)] = todayMl
        if logged.ml > 0 { lastDrink = logged.date }
        return true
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
        onChange?(WaterLogged(ml: size.ml, date: now, id: id))
        await refresh()
    }

    func undoLast() async {
        guard let u = undo, u.canUndo(at: Date()) else { return }
        undo = nil
        todayMl = max(0, todayMl - Double(u.ml))
        await WaterHealth.delete(u.sampleID)
        onChange?(u.message)
        await refresh()
    }

    /// The toast was swiped away: the drink stays, only the chance to undo it goes.
    func dismissUndo() { undo = nil }

    /// Hides the Undo button once its time is up.
    func expireUndo(at now: Date = Date()) {
        if let u = undo, !u.canUndo(at: now) { undo = nil }
    }
}
