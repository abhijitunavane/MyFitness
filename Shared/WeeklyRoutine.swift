import Combine
import Foundation

/// What to do on each day of the week, Monday first. Editable; the default is the routine in CLAUDE.md.
struct WeeklyRoutine: Equatable, Codable {
    enum Mode: String, Codable { case byWeekday, inOrder }

    var days: [PlannedWorkout]
    /// By weekday (the default), or in order: the next step is the one after the last done.
    var mode: Mode = .byWeekday
    /// The steps for "in order"; starts as the week's days.
    var order: [PlannedWorkout]
    /// Where "in order" is today, worked out on the phone from the log (see `Rotation`).
    var anchor: RotationAnchor?
    /// The step "in order" started from, and on which day; counted on from here each time.
    var rotationStart: RotationAnchor?
    /// Days before `rotationStart` as they were replayed when the order or the next step last changed.
    var frozen: [Date: PlannedWorkout] = [:]

    static let standard = WeeklyRoutine(days: [
        .video(PlannedWorkout.bodyweightHIIT), .video(PlannedWorkout.dumbbellHIIT),
        .video(PlannedWorkout.bodyweightHIIT), .video(PlannedWorkout.dumbbellHIIT),
        .video(PlannedWorkout.bodyweightHIIT), .briskWalk, .easyWalkOrRest,
    ])

    static let dayNames = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]

    init(days: [PlannedWorkout]) {
        self.days = days
        order = days
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let days = try c.decode([PlannedWorkout].self, forKey: .days)
        guard days.count == 7 else {
            throw DecodingError.dataCorruptedError(forKey: .days, in: c, debugDescription: "A week has 7 days")
        }
        self.days = days
        mode = try c.decodeIfPresent(Mode.self, forKey: .mode) ?? .byWeekday
        let order = try c.decodeIfPresent([PlannedWorkout].self, forKey: .order) ?? days
        self.order = order.isEmpty ? days : order
        anchor = try c.decodeIfPresent(RotationAnchor.self, forKey: .anchor)
        rotationStart = try c.decodeIfPresent(RotationAnchor.self, forKey: .rotationStart)
        frozen = try c.decodeIfPresent([Date: PlannedWorkout].self, forKey: .frozen) ?? [:]
    }

    /// The plan for a Gregorian weekday (1 = Sunday … 7 = Saturday).
    func plan(weekday: Int) -> PlannedWorkout { days[(weekday + 5) % 7] }

    /// Days (0 = Monday) that use the video.
    func indices(using videoID: String) -> [Int] {
        days.indices.filter { days[$0] == .video(videoID) }
    }

    func dayNames(using videoID: String) -> [String] { indices(using: videoID).map { Self.dayNames[$0] } }

    /// Makes the video's days rest days (and its steps in the order); returns which days changed.
    @discardableResult
    mutating func removeVideo(_ videoID: String) -> [Int] {
        let changed = indices(using: videoID)
        for i in changed { days[i] = .easyWalkOrRest }
        order = order.map { $0 == .video(videoID) ? .easyWalkOrRest : $0 }
        return changed
    }
}

/// "In order" is at step `index` on `day` (the start of that day).
struct RotationAnchor: Codable, Equatable {
    var day: Date
    var index: Int
}

extension Rotation {
    /// Where step `next` ends up after `change` is made to the order (by position, so a step that
    /// appears more than once keeps its own place); a removed step gives way to the one after it.
    static func follow(next: Int, count: Int, change: (inout [Int]) -> Void) -> Int {
        var positions = Array(0..<count)
        change(&positions)
        if let i = positions.firstIndex(of: next) { return i }
        let after = positions.firstIndex { $0 > next && $0 < count } ?? 0
        return min(after, max(positions.count - 1, 0))
    }

    /// The step of each day from `start` up to (not including) `end`, replaying what was done (one pass).
    static func steps(order: [PlannedWorkout], records: [WorkoutRecord], from start: RotationAnchor, until end: Date,
                      calendar: Calendar = .current) -> [Date: PlannedWorkout] {
        guard !order.isEmpty else { return [:] }
        let byDay = Dictionary(grouping: records) { calendar.startOfDay(for: $0.start) }
        var out: [Date: PlannedWorkout] = [:]
        var index = min(max(start.index, 0), order.count - 1)
        var day = calendar.startOfDay(for: start.day)
        let last = calendar.startOfDay(for: end)
        while day < last {
            out[day] = order[index]
            if advances(order[index], done: byDay[day] ?? []) { index = (index + 1) % order.count }
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        return out
    }

    /// Whether a day with these workouts finishes the step: a video needs a workout, a walk anything,
    /// a rest step passes by itself.
    static func advances(_ step: PlannedWorkout, done: [WorkoutRecord]) -> Bool {
        switch step {
        case .video: return done.contains { $0.kind != .walk }
        case .briskWalk: return !done.isEmpty
        case .easyWalkOrRest: return true
        }
    }

    struct Next: Equatable {
        var index: Int
        /// Today's step is already done, so this one is tomorrow's.
        var tomorrow: Bool
    }

    /// The step to show as NEXT in the editor.
    static func next(_ routine: WeeklyRoutine, records: [WorkoutRecord], today: Date = Date(),
                     calendar: Calendar = .current) -> Next {
        let n = routine.order.count
        let todayStart = calendar.startOfDay(for: today)
        guard n > 0, let anchor = routine.anchor ?? routine.rotationStart else { return Next(index: 0, tomorrow: false) }
        if calendar.startOfDay(for: anchor.day) > todayStart { return Next(index: anchor.index % n, tomorrow: true) }
        let now = Rotation.anchor(order: routine.order, records: records, from: anchor.day, startIndex: anchor.index,
                                  today: today, calendar: calendar)
        let doneToday = records.filter { calendar.isDate($0.start, inSameDayAs: today) }
        if !doneToday.isEmpty, advances(routine.order[now.index], done: doneToday) {
            return Next(index: (now.index + 1) % n, tomorrow: true)
        }
        return Next(index: now.index, tomorrow: false)
    }
}

/// Works out where "in order" is from what was done: a video step is done by any workout (not a
/// walk), a walk step by anything, and a rest step passes by itself at the end of its day.
enum Rotation {
    static func anchor(order: [PlannedWorkout], records: [WorkoutRecord], from start: Date, startIndex: Int = 0,
                       today: Date, calendar: Calendar = .current) -> RotationAnchor {
        let todayStart = calendar.startOfDay(for: today)
        guard !order.isEmpty else { return RotationAnchor(day: todayStart, index: 0) }
        let byDay = Dictionary(grouping: records) { calendar.startOfDay(for: $0.start) }
        var index = min(max(startIndex, 0), order.count - 1)
        var day = calendar.startOfDay(for: start)
        while day < todayStart {
            if advances(order[index], done: byDay[day] ?? []) { index = (index + 1) % order.count }
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        return RotationAnchor(day: todayStart, index: index)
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
        // The shared settings use the user's pairs; a test's own PlanSettings plans in any half kilo.
        if self === PlanSettings.shared { p.dumbbells = DumbbellSettings.shared.set }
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

    /// Switches "in order" on (with `next` as today's step) or back to weekdays.
    /// After a workout today, the chosen step is tomorrow's.
    /// `records` keep the days already replayed as they were (streaks and the week strip).
    func useOrder(_ on: Bool, next: Int, today: Date = Date(), trainedToday: Bool = false, records: [WorkoutRecord] = [],
                  calendar: Calendar = .current) {
        var r = routine
        r.mode = on ? .inOrder : .byWeekday
        if on {
            let day = calendar.startOfDay(for: today)
            let from = trainedToday ? calendar.date(byAdding: .day, value: 1, to: day) ?? day : day
            if routine.mode == .inOrder, let old = routine.rotationStart {
                let past = Rotation.steps(order: routine.order, records: records, from: old, until: min(from, day), calendar: calendar)
                r.frozen.merge(past) { _, new in new }
                let keepFrom = calendar.date(byAdding: .day, value: -400, to: day) ?? day
                r.frozen = r.frozen.filter { $0.key >= keepFrom }
            }
            let start = RotationAnchor(day: from, index: min(max(next, 0), max(r.order.count - 1, 0)))
            r.rotationStart = start
            r.anchor = start
        } else {
            r.rotationStart = nil
            r.anchor = nil
            r.frozen = [:]
        }
        routine = r
    }

    /// Where "in order" is today, from the log; changes (and syncs) only when it moved.
    func refreshRotation(records: [WorkoutRecord], today: Date = Date(), calendar: Calendar = .current) {
        guard routine.mode == .inOrder, let start = routine.rotationStart else { return }
        guard start.day <= calendar.startOfDay(for: today) else { return }      // starts tomorrow
        let anchor = Rotation.anchor(order: routine.order, records: records, from: start.day, startIndex: start.index,
                                     today: today, calendar: calendar)
        if anchor != routine.anchor { routine.anchor = anchor }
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
