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
    var reminderHour = 15
    var reminderMinute = 0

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

    /// The reminder goes out only while under half the goal.
    func needsReminder(totalMl: Double) -> Bool {
        guard reminderOn, let goal = goalMl else { return false }
        return totalMl < Double(goal) / 2
    }

    /// When to remind over the next `days` days. Today counts only if the time is still ahead
    /// and the total is still under half the goal.
    func reminderDates(from now: Date, todayTotalMl: Double, days: Int, calendar: Calendar = .current) -> [Date] {
        guard reminderOn, goalMl != nil else { return [] }
        let today = calendar.startOfDay(for: now)
        var dates: [Date] = []
        var offset = 0
        while dates.count < days {
            defer { offset += 1 }
            guard let day = calendar.date(byAdding: .day, value: offset, to: today),
                  let at = calendar.date(bySettingHour: reminderHour, minute: reminderMinute, second: 0, of: day)
            else { continue }
            if offset == 0, at <= now || !needsReminder(totalMl: todayTotalMl) { continue }
            dates.append(at)
        }
        return dates
    }

    static let reminderIDPrefix = "water-reminder."
    var reminderTitle: String { "Time for some water" }
    var reminderBody: String { "You're under half of your \(WaterFormat.amount(goalMl ?? 0)) goal today." }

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

    /// For the button's countdown: 5, 4, … 1.
    func secondsLeft(at now: Date) -> Int { max(0, Int((Self.window - now.timeIntervalSince(loggedAt)).rounded(.up))) }
}

/// Sent by the watch after a drink, so the phone updates Today and its reminder.
struct WaterLogged: Equatable {
    let ml: Int
    let date: Date

    private static let mlKey = "waterLoggedMl"
    private static let dateKey = "waterLoggedAt"

    var message: [String: Any] { [Self.mlKey: ml, Self.dateKey: date.timeIntervalSince1970] }

    init(ml: Int, date: Date) {
        self.ml = ml
        self.date = date
    }

    init?(message: [String: Any]) {
        guard let ml = message[Self.mlKey] as? Int, let t = message[Self.dateKey] as? Double else { return nil }
        self.init(ml: ml, date: Date(timeIntervalSince1970: t))
    }
}

/// The least today's total can be on the phone after drinks the watch reported: the watch's
/// samples reach the phone's Health store later (Health sync), so until they do, today's
/// total is what was shown plus those drinks. Health wins once it catches up.
struct WaterTodayFloor: Equatable {
    let day: Date
    let ml: Double

    /// The floor after `logged` arrives from the watch. A drink for another day keeps `previous`;
    /// an Undo (a negative amount) drops the floor, so the total follows Health again.
    static func after(_ logged: WaterLogged, shownMl: Double, previous: WaterTodayFloor?,
                      now: Date = Date(), calendar: Calendar = .current) -> WaterTodayFloor? {
        guard calendar.isDate(logged.date, inSameDayAs: now) else { return previous }
        guard logged.ml > 0 else { return nil }
        return WaterTodayFloor(day: calendar.startOfDay(for: logged.date), ml: shownMl + Double(logged.ml))
    }

    /// Today's total: Health's, but never below the floor on the floor's own day.
    func total(healthMl: Double, now: Date = Date(), calendar: Calendar = .current) -> Double {
        calendar.isDate(day, inSameDayAs: now) ? max(healthMl, ml) : healthMl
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
