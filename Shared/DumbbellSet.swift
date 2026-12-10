import Foundation

/// The dumbbell pairs the user owns (Settings › My dumbbells). Weights are offered and suggested
/// only in these sizes: in the workout editor, on the summary, on the watch and in the plan.
/// Adjustable dumbbells take any weight in half-kilo steps instead.
struct DumbbellSet: Codable, Equatable {
    /// The sizes offered as chips in Settings.
    static let sizes: [Double] = [1, 1.5, 2, 2.5, 3, 4, 5, 6, 7, 7.5, 8, 10, 12]
    static let standard = DumbbellSet(owned: [2, 3, 4, 5, 6, 8], adjustable: false)
    /// No limit: any half kilo (the plan without the user's pairs, as in tests).
    static let any = DumbbellSet(owned: [], adjustable: true)

    /// Sorted, each once.
    private(set) var owned: [Double]
    var adjustable: Bool

    init(owned: [Double], adjustable: Bool) {
        self.owned = Array(Set(owned)).sorted()
        self.adjustable = adjustable
    }

    /// The weights to pick from.
    var choices: [Double] {
        guard !adjustable, !owned.isEmpty else {
            return stride(from: DumbbellWeight.step, through: DumbbellWeight.maximum, by: DumbbellWeight.step).map { $0 }
        }
        return owned
    }

    /// The closest pair you own (the lighter one on a tie); any half kilo when adjustable.
    func nearest(_ kg: Double) -> Double {
        guard !adjustable, !owned.isEmpty else { return DumbbellWeight.clamped(kg) }
        return owned.min { (abs($0 - kg), $0) < (abs($1 - kg), $1) } ?? kg
    }

    mutating func toggle(_ kg: Double) {
        if let i = owned.firstIndex(of: kg) { owned.remove(at: i) } else { owned = (owned + [kg]).sorted() }
    }

    // MARK: Sent to the watch with the phone's other settings

    private static let messageKey = "dumbbells"

    func merged(into message: [String: Any]) -> [String: Any] {
        guard let data = try? JSONEncoder().encode(self) else { return message }
        return message.merging([Self.messageKey: data]) { _, new in new }
    }

    init?(message: [String: Any]) {
        guard let data = message[Self.messageKey] as? Data,
              let set = try? JSONDecoder().decode(DumbbellSet.self, from: data) else { return nil }
        self = set
    }
}

/// The user's pairs, kept on the device. The phone sends changes to the watch (`onChange`).
final class DumbbellSettings: ObservableObject {
    // In the App Group, so the widgets suggest weights in the same pairs.
    static let shared = DumbbellSettings(defaults: UserDefaults(suiteName: PlanSettings.appGroup) ?? .standard)
    private static let key = "dumbbells.set"

    @Published var set: DumbbellSet {
        didSet {
            guard set != oldValue else { return }
            defaults.set(try? JSONEncoder().encode(set), forKey: Self.key)
            onChange?()
        }
    }

    var onChange: (() -> Void)?
    private let defaults: UserDefaults

    init(defaults: UserDefaults) {
        self.defaults = defaults
        set = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(DumbbellSet.self, from: $0) } ?? .standard
    }

    /// Takes the phone's pairs from a watch message, if it has them.
    func apply(message: [String: Any]) {
        if let set = DumbbellSet(message: message), set != self.set { self.set = set }
    }
}

extension WorkoutTimeline {
    /// The weight for exercise `n`: the one picked for it in the editor (0 = None), else Plan: this
    /// phase's weight in a pair you own. nil: done without dumbbells (also the cool-down, and every
    /// exercise of a workout without dumbbells, unless a weight was picked for it).
    func plannedKg(exercise n: Int, planKg: Double, dumbbells: DumbbellSet) -> Double? {
        if let kg = exerciseKg?[n] { return kg > 0 ? kg : nil }
        guard usesDumbbells,
              let seg = segments.first(where: { $0.kind == .work && $0.exerciseNumber == n }),
              seg.block != "Cool-down" else { return nil }
        return dumbbells.nearest(planKg)
    }

    /// Every exercise that has a weight, by number.
    func plannedWeights(planKg: Double, dumbbells: DumbbellSet) -> [Int: Double] {
        var out: [Int: Double] = [:]
        for s in segments where s.kind == .work {
            if let kg = plannedKg(exercise: s.exerciseNumber, planKg: planKg, dumbbells: dumbbells) { out[s.exerciseNumber] = kg }
        }
        return out
    }

    /// With today's plan and the user's pairs.
    func plannedWeights(on date: Date = Date()) -> [Int: Double] {
        let program = Program.current
        return plannedWeights(planKg: program.suggestedKg(on: date), dumbbells: program.dumbbells)
    }
}
