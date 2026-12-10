import Foundation

/// A goal weight by a date, and how the weigh-ins are going against the safe pace for fat loss:
/// 0.25–0.75 kg a week, aiming for 0.5.
struct WeightGoal: Codable, Equatable {
    var kg: Double
    var by: Date
    /// When the goal was set and the weight then: the band and line start there.
    var setOn: Date?
    var startKg: Double?

    /// The goal after an edit: a new target (or one set before the start was kept) starts its plan now.
    func edited(kg: Double, by: Date, latest: Double?, now: Date = Date()) -> WeightGoal {
        if kg == self.kg, let setOn, let startKg { return WeightGoal(kg: kg, by: by, setOn: setOn, startKg: startKg) }
        return WeightGoal(kg: kg, by: by, setOn: latest == nil ? nil : now, startKg: latest)
    }

    init(kg: Double, by: Date, setOn: Date? = nil, startKg: Double? = nil) {
        self.kg = kg
        self.by = by
        self.setOn = setOn
        self.startKg = startKg
    }

    static let slowestKgPerWeek = 0.25
    static let fastestKgPerWeek = 0.75
    /// Faster than the band is losing too fast.
    static let tooFastKgPerWeek = fastestKgPerWeek

    enum Status: Equatable {
        case onTrack, behind, losingFast, reached
        var title: String {
            switch self {
            case .onTrack: return "On track"
            case .behind: return "Behind"
            case .losingFast: return "Losing fast"
            case .reached: return "Goal reached"
            }
        }
        var advice: String {
            switch self {
            case .onTrack: return "Keep going at this pace."
            case .behind: return "Slower than 0.25 kg a week lately."
            case .losingFast: return "Faster than 0.75 kg a week: eat a little more."
            case .reached: return "Set a new goal, or hold here."
            }
        }
    }

    /// Change in kg a week over the last 4 weeks (7-day averages at both ends); nil with under 2 weeks of data.
    static func weeklyRate(_ entries: [BodyEntry], on date: Date) -> Double? {
        let weights = entries.filter { $0.kind == .weight && $0.date <= date }.sorted { $0.date < $1.date }
        // Up to the latest weigh-in, so a week without one doesn't hide the trend; one over two
        // weeks old is no trend at all.
        guard let latest = weights.last?.date, date.timeIntervalSince(latest) <= 14 * 86_400 else { return nil }
        guard let first = weights.first, let date = Optional(latest),
              let now = BodyStats.sevenDayAverage(weights, on: date) else { return nil }
        let from = max(first.date, date.addingTimeInterval(-28 * 86_400))
        let days = date.timeIntervalSince(from) / 86_400
        guard days >= 14, let then = BodyStats.sevenDayAverage(weights, on: from) else { return nil }
        return ((now - then) / days * 7).rounded(toPlaces: 1)
    }

    func status(latest: Double, rate: Double?) -> Status? {
        if latest <= kg { return .reached }
        guard let rate else { return nil }
        if rate < -Self.tooFastKgPerWeek { return .losingFast }
        if rate > -Self.slowestKgPerWeek { return .behind }
        return .onTrack
    }

    func toGo(latest: Double) -> Double { max(latest - kg, 0).rounded(toPlaces: 1) }

    /// The program's end, 6 months after its start.
    static func defaultDate(programStart: Date, calendar: Calendar = .current) -> Date {
        calendar.date(byAdding: .month, value: 6, to: programStart) ?? programStart
    }

    struct Plan: Equatable {
        let start: Date
        let startKg: Double
        let goal: WeightGoal

        private func weeks(_ date: Date) -> Double { max(date.timeIntervalSince(start), 0) / (7 * 86_400) }

        /// The straight line from the first weigh-in to the goal.
        func line(at date: Date) -> Double {
            let total = goal.by.timeIntervalSince(start)
            guard total > 0 else { return goal.kg }
            let f = min(max(date.timeIntervalSince(start) / total, 0), 1)
            return (startKg + (goal.kg - startKg) * f).rounded(toPlaces: 1)
        }

        /// Where a safe pace puts you: lo at 0.75 kg a week, hi at 0.25, never below the goal.
        func band(at date: Date) -> (lo: Double, hi: Double) {
            let w = weeks(date)
            return (max(startKg - WeightGoal.fastestKgPerWeek * w, goal.kg).rounded(toPlaces: 1),
                    max(startKg - WeightGoal.slowestKgPerWeek * w, goal.kg).rounded(toPlaces: 1))
        }
    }

    func plan(_ entries: [BodyEntry]) -> Plan? {
        if let setOn, let startKg { return Plan(start: setOn, startKg: startKg, goal: self) }
        guard let first = entries.filter({ $0.kind == .weight }).min(by: { $0.date < $1.date }) else { return nil }
        return Plan(start: first.date, startKg: first.value, goal: self)
    }
}
