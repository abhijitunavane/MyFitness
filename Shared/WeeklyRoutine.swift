import Combine
import Foundation

/// What to do on each day of the week, Monday first. Editable; the default is the routine in CLAUDE.md.
struct WeeklyRoutine: Equatable, Codable {
    var days: [PlannedWorkout]

    static let standard = WeeklyRoutine(days: [
        .video(PlannedWorkout.bodyweightHIIT), .video(PlannedWorkout.dumbbellHIIT),
        .video(PlannedWorkout.bodyweightHIIT), .video(PlannedWorkout.dumbbellHIIT),
        .video(PlannedWorkout.bodyweightHIIT), .briskWalk, .easyWalkOrRest,
    ])

    static let dayNames = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]

    init(days: [PlannedWorkout]) { self.days = days }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let days = try c.decode([PlannedWorkout].self, forKey: .days)
        guard days.count == 7 else {
            throw DecodingError.dataCorruptedError(forKey: .days, in: c, debugDescription: "A week has 7 days")
        }
        self.days = days
    }

    /// The plan for a Gregorian weekday (1 = Sunday … 7 = Saturday).
    func plan(weekday: Int) -> PlannedWorkout { days[(weekday + 5) % 7] }

    /// Days (0 = Monday) that use the video.
    func indices(using videoID: String) -> [Int] {
        days.indices.filter { days[$0] == .video(videoID) }
    }

    func dayNames(using videoID: String) -> [String] { indices(using: videoID).map { Self.dayNames[$0] } }

    /// Makes the video's days rest days; returns which days changed.
    @discardableResult
    mutating func removeVideo(_ videoID: String) -> [Int] {
        let changed = indices(using: videoID)
        for i in changed { days[i] = .easyWalkOrRest }
        return changed
    }
}

extension PlannedWorkout: Codable {
    init(from decoder: Decoder) throws {
        let s = try decoder.singleValueContainer().decode(String.self)
        switch s {
        case "brisk": self = .briskWalk
        case "rest": self = .easyWalkOrRest
        case _ where s.hasPrefix("video:") && WorkoutTimeline.isValidVideoID(String(s.dropFirst(6))):
            self = .video(String(s.dropFirst(6)))
        default:
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Unknown plan \(s)"))
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .video(let id): try c.encode("video:" + id)
        case .briskWalk: try c.encode("brisk")
        case .easyWalkOrRest: try c.encode("rest")
        }
    }
}

/// The user's routine and program start, kept in UserDefaults. The phone edits it; the watch keeps
/// a copy of what the phone sends.
final class PlanSettings: ObservableObject {
    static let shared = PlanSettings(defaults: UserDefaults(suiteName: PlanSettings.appGroup) ?? .standard)
    /// Shared with the watch-face complication where the App Group is available.
    static let appGroup = "group.com.abhicodes.myfitness"

    private static let routineKey = "plan.routine"
    private static let startKey = "plan.start"

    private let defaults: UserDefaults
    /// Called after any change (the phone sends it to the watch).
    var onChange: (() -> Void)?

    @Published var routine: WeeklyRoutine {
        didSet {
            guard routine != oldValue else { return }
            defaults.set(try? JSONEncoder().encode(routine), forKey: Self.routineKey)
            onChange?()
        }
    }
    @Published private(set) var start: Date

    init(defaults: UserDefaults) {
        self.defaults = defaults
        routine = defaults.data(forKey: Self.routineKey).flatMap { try? JSONDecoder().decode(WeeklyRoutine.self, from: $0) }
            ?? .standard
        let t = defaults.double(forKey: Self.startKey)
        start = t > 0 ? Date(timeIntervalSince1970: t) : Program.standard.start
    }

    var program: Program {
        var p = Program(start: start)
        p.routine = routine
        return p
    }

    /// The program starts on the Monday of the week holding `date`.
    func setStart(_ date: Date) {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = Calendar.current.timeZone
        cal.firstWeekday = 2
        let monday = cal.dateInterval(of: .weekOfYear, for: date)?.start ?? cal.startOfDay(for: date)
        guard monday != start else { return }
        start = monday
        defaults.set(monday.timeIntervalSince1970, forKey: Self.startKey)
        onChange?()
    }

    /// The watch's copy: whatever the phone sent.
    func apply(_ sync: PlanSync) {
        routine = sync.routine
        if sync.start != start {
            start = sync.start
            defaults.set(sync.start.timeIntervalSince1970, forKey: Self.startKey)
            onChange?()
        }
    }
}

/// The routine and start date, sent from the phone to the watch in the application context.
struct PlanSync: Equatable {
    let routine: WeeklyRoutine
    let start: Date

    init(_ settings: PlanSettings) {
        routine = settings.routine
        start = settings.start
    }

    private static let routineKey = "planRoutine"
    private static let startKey = "planStart"

    var message: [String: Any] {
        [Self.routineKey: (try? JSONEncoder().encode(routine)) ?? Data(), Self.startKey: start.timeIntervalSince1970]
    }

    func merged(into context: [String: Any]) -> [String: Any] {
        context.merging(message) { _, new in new }
    }

    init?(message: [String: Any]) {
        guard let data = message[Self.routineKey] as? Data,
              let routine = try? JSONDecoder().decode(WeeklyRoutine.self, from: data),
              let t = message[Self.startKey] as? Double else { return nil }
        self.routine = routine
        start = Date(timeIntervalSince1970: t)
    }
}

extension Program {
    /// The program as the user set it up.
    static var current: Program { PlanSettings.shared.program }
}
