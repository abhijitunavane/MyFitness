import Foundation

/// One of the user's own drink sizes ("Glass, 250 ml").
struct WaterSize: Codable, Hashable, Identifiable {
    var id = UUID()
    var name: String
    var ml: Int
}

/// The water settings: sizes, daily goal and reminder. Set on the phone, sent to the watch.
struct WaterPlan: Codable, Equatable {
    static let maxSizes = 3
    static let mlRange = 50...2000
    static let goalStep = 250
    static let goalRange = 250...6000

    var sizes: [WaterSize]
    /// nil = Off: no ring, just today's total.
    var goalMl: Int?
    var reminderOn = true
    /// Once a day at `reminderHour`:`reminderMinute`, every so often between two times, or at set times.
    var reminderMode = ReminderMode.once
    var reminderHour = 15
    var reminderMinute = 0
    var reminderEveryMinutes = 60
    /// Minutes after midnight: the window for "every", and for spreading set times.
    var reminderFromMinute = 9 * 60
    var reminderUntilMinute = 21 * 60
    /// Minutes after midnight, sorted, for "at times".
    var reminderTimes = [9 * 60, 15 * 60, 21 * 60]
    /// Skip a reminder you're ahead of (see `expectedMl`).
    var onlyIfBehind = true

    enum ReminderMode: String, Codable, CaseIterable {
        case once, every, times
        var title: String {
            switch self {
            case .once: "Once"
            case .every: "Every"
            case .times: "At times"
            }
        }
    }

    static let standard = WaterPlan(sizes: [WaterSize(name: "Glass", ml: 250), WaterSize(name: "Bottle", ml: 750)],
                                    goalMl: 3000)

    var canAddSize: Bool { sizes.count < Self.maxSizes }

    /// Adds a size; false when there are three already or the name is empty.
    @discardableResult
    mutating func addSize(name: String, ml: Int) -> Bool {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard canAddSize, !name.isEmpty else { return false }
        sizes.append(WaterSize(name: name, ml: Self.clamped(ml)))
        return true
    }

    /// Changes a size; an empty name keeps the old one.
    mutating func updateSize(_ id: UUID, name: String, ml: Int) {
        guard let i = sizes.firstIndex(where: { $0.id == id }) else { return }
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty { sizes[i].name = name }
        sizes[i].ml = Self.clamped(ml)
    }

    /// Removes a size, but never the last one: the watch needs a button.
    mutating func removeSize(_ id: UUID) {
        guard sizes.count > 1 else { return }
        sizes.removeAll { $0.id == id }
    }

    /// The goal's − and + buttons: steps of 250 ml; below 250 it turns Off.
    mutating func stepGoal(up: Bool) {
        switch (goalMl, up) {
        case (nil, true): goalMl = Self.goalRange.lowerBound
        case (nil, false): break
        case (let g?, true): goalMl = min(g + Self.goalStep, Self.goalRange.upperBound)
        case (let g?, false): goalMl = g - Self.goalStep < Self.goalRange.lowerBound ? nil : g - Self.goalStep
        }
    }

    private static func clamped(_ ml: Int) -> Int { min(max(ml, mlRange.lowerBound), mlRange.upperBound) }

    // MARK: Reminder

    static let everyChoices = [30, 60, 90, 120, 180]
    static let maxTimes = 12
    static let spreadChoices = [2, 3, 4, 6, 8]
    /// iOS keeps 64 pending notifications per app; workout reminders need some of them.
    static let maxPendingReminders = 40

    /// The day's reminder times, in minutes after midnight.
    var reminderMinutes: [Int] {
        switch reminderMode {
        case .once:
            return [reminderHour * 60 + reminderMinute]
        case .every:
            guard reminderUntilMinute >= reminderFromMinute, reminderEveryMinutes > 0 else { return [] }
            return Array(stride(from: reminderFromMinute, through: reminderUntilMinute, by: reminderEveryMinutes))
        case .times:
            return Array(Set(reminderTimes)).sorted()
        }
    }

    /// Where you'd be by a reminder: the k-th of the day's n reminders expects k/(n+1) of the goal
    /// (half the goal for a single one). nil without a goal or for a time that isn't a reminder.
    func expectedMl(atMinute minute: Int) -> Double? {
        let all = reminderMinutes
        guard let goal = goalMl, let i = all.firstIndex(of: minute) else { return nil }
        return Double(goal) * Double(i + 1) / Double(all.count + 1)
    }

    /// The reminders to schedule over the next `days` days, at most `maxPendingReminders`. Today's
    /// are checked against today's total: none once the goal is reached, and with `onlyIfBehind`
    /// none you're already ahead of. Later days' are all kept: the app re-plans after each drink.
    func reminders(from now: Date, todayTotalMl: Double, days: Int, calendar: Calendar = .current) -> [WaterReminder] {
        guard reminderOn else { return [] }
        let today = calendar.startOfDay(for: now)
        let goalMet = goalMl.map { todayTotalMl >= Double($0) } ?? false
        var result: [WaterReminder] = []
        for offset in 0..<days {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today) else { continue }
            for minute in reminderMinutes {
                guard let at = calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: day),
                      at > now else { continue }
                let expected = expectedMl(atMinute: minute)
                if offset == 0 {
                    if goalMet { continue }
                    if onlyIfBehind, let expected, todayTotalMl >= expected { continue }
                }
                result.append(WaterReminder(date: at, expectedMl: expected, isToday: offset == 0))
                if result.count == Self.maxPendingReminders { return result }
            }
        }
        return result
    }

    @discardableResult
    mutating func addTime(_ minute: Int) -> Bool {
        guard (0..<24 * 60).contains(minute), !reminderTimes.contains(minute),
              reminderTimes.count < Self.maxTimes else { return false }
        reminderTimes.append(minute)
        reminderTimes.sort()
        return true
    }

    /// Removes a time, but never the last one.
    mutating func removeTime(_ minute: Int) {
        guard Set(reminderTimes).subtracting([minute]).count > 0 else { return }
        reminderTimes.removeAll { $0 == minute }
    }

    /// Changes a time where it is, so its row (and an open picker) stays put; `reminderMinutes`
    /// sorts and drops repeats.
    mutating func changeTime(_ old: Int, to new: Int) {
        guard let i = reminderTimes.firstIndex(of: old), (0..<24 * 60).contains(new) else { return }
        reminderTimes[i] = new
    }

    /// The quick picks: `count` times spread evenly from `reminderFromMinute` to
    /// `reminderUntilMinute`, each to the nearest quarter hour.
    mutating func spreadTimes(_ count: Int) {
        let from = reminderFromMinute, until = max(reminderUntilMinute, reminderFromMinute)
        guard count > 1 else { reminderTimes = [from]; return }
        let step = Double(until - from) / Double(count - 1)
        let times = (0..<count).map { i in Int(((Double(from) + step * Double(i)) / 15).rounded()) }
        reminderTimes = Array(Set(times.map { min($0 * 15, 24 * 60 - 15) })).sorted()
    }

    static func partOfDay(_ minute: Int) -> String {
        switch minute {
        case ..<(12 * 60): "Morning"
        case ..<(17 * 60): "Afternoon"
        default: "Evening"
        }
    }

    static let reminderIDPrefix = "water-reminder."
    var reminderTitle: String { "Time for some water" }

    /// Today's reminders say where you are; later days' only where you'd be (today's total is
    /// unknown when they're scheduled). The amount you'd be at is shown to the nearest 50 ml.
    func reminderBody(_ reminder: WaterReminder, totalMl: Double) -> String {
        let goal = goalMl.map { WaterFormat.amount($0) }
        let expected = reminder.expectedMl.map { WaterFormat.amount(Int(($0 / 50).rounded()) * 50) }
        switch (reminder.isToday, goal, expected) {
        case (true, let goal?, let expected?):
            return totalMl < (reminder.expectedMl ?? 0)
                ? "\(WaterFormat.total(totalMl)) so far. You'd be at \(expected) by now to reach \(goal) today."
                : "\(WaterFormat.total(totalMl)) so far of your \(goal) goal."
        case (false, let goal?, let expected?):
            return "Aim for \(expected) by now to reach \(goal) today."
        case (true, _, _):
            return "\(WaterFormat.total(totalMl)) so far today."
        default:
            return "A glass now keeps you going."
        }
    }

    /// The days (start of day, as given) whose total reached the goal.
    func goalMetDays(_ totals: [Date: Double]) -> Set<Date> {
        guard let goal = goalMl else { return [] }
        return Set(totals.filter { $0.value >= Double(goal) }.keys)
    }

    // MARK: Sync

    private static let messageKey = "waterPlan"

    func merged(into context: [String: Any]) -> [String: Any] {
        guard let data = try? JSONEncoder().encode(self) else { return context }
        return context.merging([Self.messageKey: data]) { _, new in new }
    }

    private enum CodingKeys: String, CodingKey {
        case sizes, goalMl, reminderOn, reminderMode, reminderHour, reminderMinute, reminderEveryMinutes
        case reminderFromMinute, reminderUntilMinute, reminderTimes, onlyIfBehind
    }

    /// Fields added later fall back to their defaults, so an older saved plan (or an older
    /// watch's) still loads.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        sizes = try c.decode([WaterSize].self, forKey: .sizes)
        goalMl = try c.decodeIfPresent(Int.self, forKey: .goalMl)
        reminderOn = try c.decodeIfPresent(Bool.self, forKey: .reminderOn) ?? reminderOn
        reminderMode = try c.decodeIfPresent(ReminderMode.self, forKey: .reminderMode) ?? reminderMode
        reminderHour = try c.decodeIfPresent(Int.self, forKey: .reminderHour) ?? reminderHour
        reminderMinute = try c.decodeIfPresent(Int.self, forKey: .reminderMinute) ?? reminderMinute
        reminderEveryMinutes = try c.decodeIfPresent(Int.self, forKey: .reminderEveryMinutes) ?? reminderEveryMinutes
        reminderFromMinute = try c.decodeIfPresent(Int.self, forKey: .reminderFromMinute) ?? reminderFromMinute
        reminderUntilMinute = try c.decodeIfPresent(Int.self, forKey: .reminderUntilMinute) ?? reminderUntilMinute
        reminderTimes = try c.decodeIfPresent([Int].self, forKey: .reminderTimes) ?? reminderTimes
        onlyIfBehind = try c.decodeIfPresent(Bool.self, forKey: .onlyIfBehind) ?? onlyIfBehind
        // Before the modes, a goal of Off meant no reminder (the switch was greyed out but on).
        if !c.contains(.reminderMode), goalMl == nil { reminderOn = false }
    }

    init(sizes: [WaterSize], goalMl: Int?) {
        self.sizes = sizes
        self.goalMl = goalMl
    }

    init?(message: [String: Any]) {
        guard let data = message[Self.messageKey] as? Data,
              let plan = try? JSONDecoder().decode(WaterPlan.self, from: data) else { return nil }
        self = plan
    }
}

/// One scheduled reminder: when, and how much you'd have drunk by then (nil without a goal).
struct WaterReminder: Equatable {
    let date: Date
    let expectedMl: Double?
    /// Scheduled knowing today's total; later days' don't know theirs yet.
    let isToday: Bool

    func id(calendar: Calendar = .current) -> String {
        let p = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        return WaterPlan.reminderIDPrefix + String(format: "%04d-%02d-%02dT%02d:%02d",
                                                   p.year ?? 0, p.month ?? 0, p.day ?? 0, p.hour ?? 0, p.minute ?? 0)
    }
}

/// The reminder's buttons: log one of your sizes, or remind again in 30 minutes.
enum WaterReminderAction: Equatable {
    case log(WaterSize)
    case snooze

    static let categoryID = "water.reminder"
    static let snoozeMinutes = 30
    private static let logPrefix = "water.log."

    var identifier: String {
        switch self {
        case .log(let size): Self.logPrefix + size.id.uuidString
        case .snooze: "water.snooze"
        }
    }

    var title: String {
        switch self {
        case .log(let size): "Log \(size.name), \(WaterFormat.amount(size.ml))"
        case .snooze: "Remind me in \(Self.snoozeMinutes) min"
        }
    }

    /// nil for a size that has since been deleted.
    init?(identifier: String, plan: WaterPlan) {
        if identifier == Self.snooze.identifier { self = .snooze; return }
        guard identifier.hasPrefix(Self.logPrefix),
              let size = plan.sizes.first(where: { Self.log($0).identifier == identifier }) else { return nil }
        self = .log(size)
    }

    static func all(for plan: WaterPlan) -> [WaterReminderAction] { plan.sizes.map { .log($0) } + [.snooze] }
}

/// Today's water: the total against the goal.
struct WaterDay: Equatable {
    var totalMl: Double
    var goalMl: Int?

    /// 0…1 for the ring; 0 without a goal.
    var progress: Double {
        guard let goal = goalMl, goal > 0 else { return 0 }
        return min(totalMl / Double(goal), 1)
    }

    var toGoMl: Double {
        guard let goal = goalMl else { return 0 }
        return max(Double(goal) - totalMl, 0)
    }

    var isGoalMet: Bool { goalMl.map { totalMl >= Double($0) } ?? false }
}

enum WaterFormat {
    /// Today's total, always in litres with two decimals: "1.75 L".
    static func total(_ ml: Double) -> String { String(format: "%.2f L", ml / 1000) }

    /// A size or a goal: "750 ml", "1.5 L", "3 L".
    static func amount(_ ml: Int) -> String {
        guard ml >= 1000 else { return "\(ml) ml" }
        var text = String(format: "%.2f", Double(ml) / 1000)
        while text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
        return text + " L"
    }

    static func amount(_ ml: Double) -> String { amount(Int(ml.rounded())) }
}

/// The last drink, which can be taken back for a few seconds.
struct WaterUndo: Equatable {
    static let window: TimeInterval = 5
    let sampleID: UUID
    let ml: Int
    let sizeName: String
    let loggedAt: Date

    func canUndo(at now: Date) -> Bool { now.timeIntervalSince(loggedAt) < Self.window }

    /// Tells the other device: the drink's own time, so a late Undo after midnight is yesterday's.
    var message: WaterLogged { WaterLogged(ml: -ml, date: loggedAt, id: sampleID) }

    /// For the button's countdown: 5, 4, … 1.
    func secondsLeft(at now: Date) -> Int { max(0, Int((Self.window - now.timeIntervalSince(loggedAt)).rounded(.up))) }
}

/// Sent to the other device (phone or watch) after a drink or an Undo here, so its Today, ring,
/// complication and reminders update at once. `id` is the drink's Health sample: the other device
/// counts it until its own Health has synced that sample (see `WaterPending`).
struct WaterLogged: Equatable {
    let ml: Int
    let date: Date
    let id: UUID?

    private static let mlKey = "waterLoggedMl"
    private static let dateKey = "waterLoggedAt"
    private static let idKey = "waterLoggedID"

    var message: [String: Any] {
        var m: [String: Any] = [Self.mlKey: ml, Self.dateKey: date.timeIntervalSince1970]
        if let id { m[Self.idKey] = id.uuidString }
        return m
    }

    init(ml: Int, date: Date, id: UUID? = nil) {
        self.ml = ml
        self.date = date
        self.id = id
    }

    init?(message: [String: Any]) {
        guard let ml = message[Self.mlKey] as? Int, let t = message[Self.dateKey] as? Double else { return nil }
        self.init(ml: ml, date: Date(timeIntervalSince1970: t),
                  id: (message[Self.idKey] as? String).flatMap(UUID.init(uuidString:)))
    }
}

/// Today's drinks and Undos from the other device that Health here may not have yet (Health sync
/// between iPhone and watch takes a while). Each is matched to Health by its sample's ID, so it
/// counts exactly once: added while Health here lacks it, nothing once it's there. Drinks logged
/// here are in Health here already, so they always count. Kept on the device, so a relaunch
/// doesn't forget them.
struct WaterPending: Codable, Equatable {
    private struct Entry: Codable, Equatable {
        let id: UUID
        let ml: Int
        let date: Date
        /// An Undo there: the drink is taken off while Health here still has it.
        let removed: Bool
    }

    private var entries: [Entry] = []
    /// Today's undone drinks, so a drink that arrives late or twice after its Undo stays out.
    private var undone: [UUID: Date] = [:]
    /// Today's drinks already received, so one sent again (a catch-up batch) after Health here has
    /// it and it was forgotten isn't counted a second time.
    private var seen: [UUID: Date] = [:]

    init() {}

    private enum CodingKeys: String, CodingKey { case entries, undone, seen }

    /// `seen` is new: a list saved before it still loads.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        entries = try c.decode([Entry].self, forKey: .entries)
        undone = try c.decode([UUID: Date].self, forKey: .undone)
        seen = try c.decodeIfPresent([UUID: Date].self, forKey: .seen) ?? [:]
    }

    var ids: Set<UUID> { Set(entries.map(\.id)) }

    /// Returns false if it changed nothing (another day, no ID, or already received).
    @discardableResult
    mutating func receive(_ logged: WaterLogged, now: Date = Date(), calendar: Calendar = .current) -> Bool {
        guard let id = logged.id, calendar.isDate(logged.date, inSameDayAs: now), undone[id] == nil else { return false }
        if logged.ml > 0 {
            guard seen[id] == nil, !entries.contains(where: { $0.id == id }) else { return false }
            seen[id] = logged.date
            entries.append(Entry(id: id, ml: logged.ml, date: logged.date, removed: false))
        } else {
            undone[id] = logged.date
            // Undone before it ever reached Health here: just forget it.
            let wasPending = entries.contains { $0.id == id }
            entries.removeAll { $0.id == id }
            if !wasPending { entries.append(Entry(id: id, ml: -logged.ml, date: logged.date, removed: true)) }
        }
        return true
    }

    /// What to add to Health's total for today, given which of `ids` Health here has.
    func adjustment(present: Set<UUID>, now: Date = Date(), calendar: Calendar = .current) -> Double {
        entries.filter { calendar.isDate($0.date, inSameDayAs: now) }.reduce(0) { sum, e in
            switch (e.removed, present.contains(e.id)) {
            case (false, false): sum + Double(e.ml)
            case (true, true): sum - Double(e.ml)
            default: sum
            }
        }
    }

    /// The latest drink from the other device that Health here doesn't have yet.
    func latestUnsynced(present: Set<UUID>) -> Date? {
        entries.filter { !$0.removed && !present.contains($0.id) }.map(\.date).max()
    }

    /// Forgets what Health here has caught up with, and other days. Only entries in `checked` (the
    /// IDs Health was asked about; nil for all) can be settled: one that came in meanwhile stays.
    mutating func prune(present: Set<UUID>, checked: Set<UUID>? = nil, now: Date = Date(),
                        calendar: Calendar = .current) {
        entries.removeAll { e in
            !calendar.isDate(e.date, inSameDayAs: now)
                || (checked?.contains(e.id) ?? true) && e.removed != present.contains(e.id)
        }
        undone = undone.filter { calendar.isDate($0.value, inSameDayAs: now) }
        seen = seen.filter { calendar.isDate($0.value, inSameDayAs: now) }
    }
}

/// The water settings, kept on the device. The phone sends changes to the watch (`onChange`).
final class WaterSettings: ObservableObject {
    static let shared = WaterSettings(defaults: .standard)
    private static let key = "water.plan"

    @Published var plan: WaterPlan {
        didSet {
            guard plan != oldValue else { return }
            defaults.set(try? JSONEncoder().encode(plan), forKey: Self.key)
            onChange?()
            if self === Self.shared { WaterWidgetState.publish(plan: plan) }
        }
    }

    var onChange: (() -> Void)?
    private let defaults: UserDefaults

    init(defaults: UserDefaults) {
        self.defaults = defaults
        plan = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(WaterPlan.self, from: $0) } ?? .standard
    }

    /// Takes the phone's settings from a watch message, if it has them.
    func apply(message: [String: Any]) {
        if let plan = WaterPlan(message: message), plan != self.plan { self.plan = plan }
    }
}

/// Today's drinks and Undos sent from this device. A single live message only gets through while
/// the other app is in front and awake; otherwise it waits in a queue for minutes. So the whole
/// day's list is sent again, as one batch, when the other app comes to the front. The other device
/// counts each drink once (`WaterPending` matches them by sample ID).
struct WaterJournal: Codable, Equatable {
    private struct Entry: Codable, Equatable {
        let ml: Int
        let date: Date
        let id: UUID
    }

    private var entries: [Entry] = []

    /// Adds a drink or Undo (only one with a Health sample ID counts) and forgets other days.
    mutating func record(_ logged: WaterLogged, now: Date = Date(), calendar: Calendar = .current) {
        entries.removeAll { !calendar.isDate($0.date, inSameDayAs: now) }
        guard let id = logged.id, calendar.isDate(logged.date, inSameDayAs: now) else { return }
        let entry = Entry(ml: logged.ml, date: logged.date, id: id)
        if !entries.contains(entry) { entries.append(entry) }
    }

    /// Today's, in the order they happened here.
    func today(now: Date = Date(), calendar: Calendar = .current) -> [WaterLogged] {
        entries.filter { calendar.isDate($0.date, inSameDayAs: now) }.map { WaterLogged(ml: $0.ml, date: $0.date, id: $0.id) }
    }

    private static let storeKey = "water.journal"

    /// Kept across relaunches (a request can wake the app in the background).
    static func load(_ defaults: UserDefaults = .standard) -> WaterJournal {
        defaults.data(forKey: storeKey).flatMap { try? JSONDecoder().decode(WaterJournal.self, from: $0) } ?? WaterJournal()
    }

    func save(_ defaults: UserDefaults = .standard) {
        defaults.set(try? JSONEncoder().encode(self), forKey: Self.storeKey)
    }

    private static let batchKey = "waterBatch"
    private static let requestKey = "waterBatchRequest"

    /// Asks the other device for its batch (the watch asks as it comes to the front).
    static let request: [String: Any] = [requestKey: true]
    static func isRequest(_ message: [String: Any]) -> Bool { message[requestKey] as? Bool == true }

    static func batchMessage(_ drinks: [WaterLogged]) -> [String: Any] { [batchKey: drinks.map(\.message)] }

    /// Nil if `message` isn't a batch.
    static func batch(from message: [String: Any]) -> [WaterLogged]? {
        guard let list = message[batchKey] as? [[String: Any]] else { return nil }
        return list.compactMap(WaterLogged.init(message:))
    }
}

/// Swiping the Undo toast away, like a notification: down or to either side. Up only stretches a
/// little and springs back.
enum ToastSwipe {
    static let downDistance: CGFloat = 40
    static let sideDistance: CGFloat = 90
    /// A flick: where the drag would carry on to.
    static let flickDistance: CGFloat = 120

    static func dismisses(translation: CGSize, predictedEnd: CGSize) -> Bool {
        translation.height >= downDistance || abs(translation.width) >= sideDistance
            || predictedEnd.height >= flickDistance || abs(predictedEnd.width) >= flickDistance * 1.5
    }

    /// Where the toast sits under the finger.
    static func offset(for translation: CGSize) -> CGSize {
        let height = translation.height >= 0 ? translation.height : -(sqrt(-translation.height) * 1.5)
        return CGSize(width: translation.width, height: height)
    }
}
