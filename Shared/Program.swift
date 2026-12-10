import Foundation

/// What the weekly routine says to do on a day (see CLAUDE.md).
enum PlannedWorkout: Hashable, Sendable, CaseIterable {
    static let allCases: [PlannedWorkout] = [.video(bodyweightHIIT), .video(dumbbellHIIT), .briskWalk, .easyWalkOrRest]

    case video(String)
    case briskWalk
    case easyWalkOrRest

    var isRestDay: Bool { self == .easyWalkOrRest }

    static let bodyweightHIIT = "cbKkB3POqaY"
    static let dumbbellHIIT = "WxAkMuXERBE"

    var title: String {
        switch self {
        case .video(let id): return WorkoutTimeline.find(id)?.title ?? "Video workout"
        case .briskWalk: return "Brisk walk"
        case .easyWalkOrRest: return "Easy walk + stretch, or rest"
        }
    }

    /// For the rectangular watch-face complication.
    var mediumTitle: String {
        switch self {
        case .video(let id):
            switch id {
            case Self.dumbbellHIIT: return "Dumbbell HIIT"
            case Self.bodyweightHIIT: return "Bodyweight HIIT"
            default: return WorkoutTimeline.find(id)?.title ?? "Video workout"
            }
        case .briskWalk: return "Brisk walk"
        case .easyWalkOrRest: return "Rest day"
        }
    }

    /// For small watch-face complications.
    var shortTitle: String {
        switch self {
        case .video(let id):
            switch id {
            case Self.dumbbellHIIT: return "Weights"
            case Self.bodyweightHIIT: return "HIIT"
            default: return "Video"
            }
        case .briskWalk: return "Walk"
        case .easyWalkOrRest: return "Rest"
        }
    }

    var icon: String {
        switch self {
        case .video: return "flame.fill"
        case .briskWalk: return "figure.walk"
        case .easyWalkOrRest: return "leaf.fill"
        }
    }
}

/// The six-month fat-loss program: a weekly routine, dumbbell phases by month,
/// and a lighter week every fourth week.
struct Program {
    enum Phase: Equatable {
        case month1, months2to3, months4to6

        var weightRange: String {
            switch self {
            case .month1: return "2–4 kg"
            case .months2to3: return "5 kg"
            case .months4to6: return "6–8 kg"
            }
        }

        var title: String {
            switch self {
            case .month1: return "Month 1"
            case .months2to3: return "Months 2–3"
            case .months4to6: return "Months 4–6"
            }
        }

        fileprivate var normalKg: Double {
            switch self {
            case .month1: return 3
            case .months2to3: return 5
            case .months4to6: return 7
            }
        }
    }

    /// The Monday the program started.
    let start: Date
    var calendar: Calendar = .current
    var routine: WeeklyRoutine = .standard
    /// The pairs the user owns: suggestions are rounded to one of them.
    var dumbbells: DumbbellSet = .any

    /// Monday 30 Nov 2026, the week the routine was decided (4 Dec 2026).
    static let standard = Program(start: Calendar.current.date(from: DateComponents(year: 2026, month: 11, day: 30))!)

    func plan(on date: Date) -> PlannedWorkout {
        guard routine.mode == .inOrder, !routine.order.isEmpty else {
            return routine.plan(weekday: calendar.component(.weekday, from: date))
        }
        // From where the phone last worked it out, one step a day after that (no misses assumed).
        let anchor = routine.anchor ?? RotationAnchor(day: calendar.startOfDay(for: start), index: 0)
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: anchor.day),
                                           to: calendar.startOfDay(for: date)).day ?? 0
        let n = routine.order.count
        return routine.order[((anchor.index + days) % n + n) % n]
    }

    /// "In order": what each past day's step really was, replayed from the log (so a missed workout
    /// counts as missed, not as the rest day one-step-a-day would put there). Empty by weekday.
    func pastPlans(_ records: [WorkoutRecord], through today: Date) -> [Date: PlannedWorkout] {
        guard routine.mode == .inOrder, let start = routine.rotationStart else { return [:] }
        let replayed = Rotation.steps(order: routine.order, records: records, from: start, until: today, calendar: calendar)
        return routine.frozen.merging(replayed) { _, new in new }
    }

    /// 1-based program week; days before the start count as week 1.
    func week(on date: Date) -> Int {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: start),
                                           to: calendar.startOfDay(for: date)).day ?? 0
        return max(days, 0) / 7 + 1
    }

    func isLighterWeek(on date: Date) -> Bool { week(on: date) % 4 == 0 }

    func phase(on date: Date) -> Phase {
        let months = calendar.dateComponents([.month], from: calendar.startOfDay(for: start), to: date).month ?? 0
        switch months {
        case ..<1: return .month1
        case 1..<3: return .months2to3
        default: return .months4to6
        }
    }

    /// The heaviest the phase suggests (the top of "2–4 kg").
    func phaseTopKg(on date: Date) -> Double {
        switch phase(on: date) {
        case .month1: return 4
        case .months2to3: return 5
        case .months4to6: return 8
        }
    }

    /// A personal record: heavier than this phase of the plan suggests.
    func isAbovePhase(_ kg: Double, on date: Date) -> Bool { kg > phaseTopKg(on: date) }

    /// The phase's usual weight, a kilo less in a lighter week, in a pair the user owns.
    func suggestedKg(on date: Date) -> Double {
        isLighterWeek(on: date) ? lighterKg(on: date) : usualKg(on: date)
    }

    /// The phase's weight in a normal week, in a pair the user owns.
    func usualKg(on date: Date) -> Double { dumbbells.nearest(phase(on: date).normalKg) }

    /// The phase's weight in a lighter week (a kilo less), in a pair the user owns: the next pair
    /// down when a kilo less rounds back up to the usual pair; the usual one if there's none lighter.
    func lighterKg(on date: Date) -> Double {
        let usual = usualKg(on: date)
        let kiloLess = dumbbells.nearest(phase(on: date).normalKg - 1)
        if kiloLess < usual { return kiloLess }
        return dumbbells.owned.filter { $0 < usual }.max() ?? usual
    }

    // MARK: Progress

    struct WeekTotal: Equatable, Identifiable {
        let week: Int
        var workouts = 0
        var minutes: Double = 0
        var activeEnergy: Double = 0
        var id: Int { week }
    }

    func weeklyTotals(_ records: [WorkoutRecord]) -> [WeekTotal] {
        var totals: [Int: WeekTotal] = [:]
        for r in records {
            let w = week(on: r.start)
            var t = totals[w] ?? WeekTotal(week: w)
            t.workouts += 1
            t.minutes += r.duration / 60
            t.activeEnergy += r.activeEnergy ?? 0
            totals[w] = t
        }
        return totals.values.sorted { $0.week < $1.week }
    }

    struct WeightPoint: Equatable, Identifiable {
        let date: Date
        let kg: Double
        var id: Date { date }
    }

    static func weightTrend(_ records: [WorkoutRecord]) -> [WeightPoint] {
        records.compactMap { r in r.dumbbellKg.map { WeightPoint(date: r.start, kg: $0) } }
            .sorted { $0.date < $1.date }
    }

    struct DayStatus: Identifiable {
        enum State: Equatable { case done, missed, today, upcoming, rest }
        let date: Date
        let plan: PlannedWorkout
        let state: State
        var id: Date { date }
    }

    /// Monday to Sunday of today's program week, with what happened on each day.
    func weekStatus(_ records: [WorkoutRecord], today: Date) -> [DayStatus] {
        let monday = calendar.date(byAdding: .day, value: (week(on: today) - 1) * 7,
                                   to: calendar.startOfDay(for: start))!
        let todayStart = calendar.startOfDay(for: today)
        let past = pastPlans(records, through: today)
        return (0..<7).map { offset in
            let day = calendar.date(byAdding: .day, value: offset, to: monday)!
            let plan = past[day] ?? plan(on: day)
            let done = records.contains { calendar.isDate($0.start, inSameDayAs: day) }
            let state: DayStatus.State
            if done { state = .done }
            else if day == todayStart { state = .today }
            else if plan.isRestDay { state = .rest }
            else if day < todayStart { state = .missed }
            else { state = .upcoming }
            return DayStatus(date: day, plan: plan, state: state)
        }
    }
}

// MARK: Streaks

extension Program {
    /// Planned days done in a row, ending today. A rest day (Sunday) never breaks it, and counts
    /// only if a workout was done; today counts once done but doesn't break it before then.
    func streak(_ records: [WorkoutRecord], today: Date) -> Int {
        let doneDays = Set(records.map { calendar.startOfDay(for: $0.start) })
        let past = pastPlans(records, through: today)
        let first = calendar.startOfDay(for: start)
        var day = calendar.startOfDay(for: today)
        var count = 0
        if !doneDays.contains(day) { day = calendar.date(byAdding: .day, value: -1, to: day)! }
        while day >= first {
            if doneDays.contains(day) { count += 1 }
            else if !(past[day] ?? plan(on: day)).isRestDay { break }
            day = calendar.date(byAdding: .day, value: -1, to: day)!
        }
        return count
    }

    /// The longest streak since the program started, up to today.
    func bestStreak(_ records: [WorkoutRecord], today: Date) -> Int {
        let doneDays = Set(records.map { calendar.startOfDay(for: $0.start) })
        let past = pastPlans(records, through: today)
        var day = calendar.startOfDay(for: start)
        let last = calendar.startOfDay(for: today)
        var best = 0, run = 0
        while day <= last {
            if doneDays.contains(day) { run += 1; best = max(best, run) }
            else if !(past[day] ?? plan(on: day)).isRestDay, day < last { run = 0 }
            day = calendar.date(byAdding: .day, value: 1, to: day)!
        }
        return best
    }
}

// MARK: Watch-face complication

extension Program {
    /// "3 kg · 35 min" for a workout with dumbbells, "28 min" without (the complication and the watch's Today page).
    func workoutDetail(_ t: WorkoutTimeline, on date: Date) -> String {
        let minutes = "\(Int((t.videoLength / 60).rounded())) min"
        return t.usesDumbbells ? "\(DumbbellWeight.text(suggestedKg(on: date))) · \(minutes)" : minutes
    }

    /// The second line of the rectangular complication: weight and length, or what a walk day is.
    func complicationDetail(on date: Date, bundle: Bundle = .main) -> String {
        switch plan(on: date) {
        case .video(let id):
            guard let t = WorkoutTimeline.find(id, bundle: bundle) else { return "" }
            return workoutDetail(t, on: date)
        case .briskWalk: return "45–60 min"
        case .easyWalkOrRest: return "Easy walk or rest"
        }
    }

    /// When the complication should show a new day: now, then each midnight for `days` days.
    static func complicationDates(from now: Date, days: Int = 7, calendar: Calendar = .current) -> [Date] {
        let today = calendar.startOfDay(for: now)
        return [now] + (1...days).compactMap { calendar.date(byAdding: .day, value: $0, to: today) }
    }
}
