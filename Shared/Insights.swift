import Foundation

/// The maths behind the Progress tab's insights: heart rate on the same video over time and
/// personal records.
enum Insights {
    /// One exercise's heart rate, averaged over every time it was done.
    struct Move: Hashable, Identifiable {
        let name: String
        let averageHeartRate: Double
        let peakHeartRate: Double
        let times: Int
        var id: String { name }
    }

    struct HeatDay: Hashable, Identifiable {
        enum Level: Hashable { case none, walk, workout, future }
        let date: Date
        let level: Level
        let count: Int
        var id: Date { date }
    }

    /// The last 53 weeks, Monday to Sunday, ending with this week: what was done on each day.
    static func yearGrid(_ records: [WorkoutRecord], today: Date, calendar: Calendar = .current) -> [[HeatDay]] {
        let todayStart = calendar.startOfDay(for: today)
        let weekday = calendar.component(.weekday, from: todayStart)        // 1 = Sunday
        let monday = calendar.date(byAdding: .day, value: -((weekday + 5) % 7), to: todayStart)!
        let first = calendar.date(byAdding: .day, value: -52 * 7, to: monday)!
        let byDay = Dictionary(grouping: records) { calendar.startOfDay(for: $0.start) }
        return (0..<53).map { w in
            (0..<7).map { d in
                let day = calendar.date(byAdding: .day, value: w * 7 + d, to: first)!
                let rs = byDay[day] ?? []
                let level: HeatDay.Level = day > todayStart ? .future
                    : rs.contains { $0.kind != .walk } ? .workout : rs.isEmpty ? .none : .walk
                return HeatDay(date: day, level: level, count: rs.count)
            }
        }
    }

    static func workoutsInYearGrid(_ weeks: [[HeatDay]]) -> Int { weeks.joined().reduce(0) { $0 + $1.count } }

    struct ExerciseBest: Hashable, Identifiable {
        let name: String
        let kg: Double
        let date: Date
        var id: String { name }
    }

    /// A personal record: above what this phase of the plan suggests, and heavier than ever before
    /// for the exercise.
    static func isNewPR(kg: Double, exercise: String, on date: Date, history: [WorkoutRecord], program: Program) -> Bool {
        guard program.isAbovePhase(kg, on: date) else { return false }
        let before = history.filter { $0.start < date }.flatMap { $0.exercises ?? [] }
            .filter { $0.name == exercise }.compactMap(\.kg).max() ?? 0
        return kg > before
    }

    /// Each exercise's heaviest weight (the first time it was lifted), heaviest first.
    static func heaviestPerExercise(_ records: [WorkoutRecord]) -> [ExerciseBest] {
        var best: [String: ExerciseBest] = [:]
        for r in records.sorted(by: { $0.start < $1.start }) {
            for e in r.exercises ?? [] {
                guard let kg = e.kg, kg > 0, kg > (best[e.name]?.kg ?? 0) else { continue }
                best[e.name] = ExerciseBest(name: e.name, kg: kg, date: r.start)
            }
        }
        return best.values.sorted { ($0.kg, $1.name) > ($1.kg, $0.name) }
    }

    /// The exercises with the highest peak heart rate over the last `days` days, by name.
    static func hardestMoves(_ records: [WorkoutRecord], now: Date, days: Int = 28, limit: Int = 4) -> [Move] {
        let since = now.addingTimeInterval(-Double(days) * 86_400)
        var all: [String: [ExerciseResult]] = [:]
        for r in records where r.start >= since {
            for e in r.exercises ?? [] where e.peakHeartRate != nil { all[e.name, default: []].append(e) }
        }
        func mean(_ xs: [Double]) -> Double { (xs.reduce(0, +) / Double(xs.count)).rounded() }
        return all.map { name, es in
            Move(name: name, averageHeartRate: mean(es.compactMap(\.averageHeartRate)),
                 peakHeartRate: mean(es.compactMap(\.peakHeartRate)), times: es.count)
        }
        .sorted { ($0.peakHeartRate, $0.averageHeartRate, $1.name) > ($1.peakHeartRate, $1.averageHeartRate, $0.name) }
        .prefix(limit).map { $0 }
    }

    struct HeartRatePoint: Hashable, Identifiable {
        let date: Date
        let bpm: Double
        var id: Date { date }
    }

    /// Average heart rate of each workout of one video, oldest first.
    static func heartRateTrend(_ records: [WorkoutRecord], videoID: String) -> [HeartRatePoint] {
        records.filter { $0.videoID == videoID }
            .compactMap { r in r.averageHeartRate.map { HeartRatePoint(date: r.start, bpm: $0) } }
            .sorted { $0.date < $1.date }
    }

    /// Videos done at least twice with heart rate, most done first.
    static func videosWithHeartRateTrend(_ records: [WorkoutRecord]) -> [String] {
        var counts: [String: Int] = [:]
        for r in records where r.averageHeartRate != nil { if let id = r.videoID { counts[id, default: 0] += 1 } }
        return counts.filter { $0.value >= 2 }.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.map(\.key)
    }

    /// The latest few workouts' average against the first few (up to three each, never overlapping).
    /// Lower means the same video is getting easier for the heart.
    static func heartRateChange(_ points: [HeartRatePoint]) -> Double? {
        guard points.count >= 2 else { return nil }
        let n = min(3, points.count / 2)
        func mean(_ p: ArraySlice<HeartRatePoint>) -> Double { p.reduce(0) { $0 + $1.bpm } / Double(p.count) }
        return (mean(points.suffix(n)) - mean(points.prefix(n)) ).rounded(toPlaces: 1)
    }

    struct Heaviest: Hashable {
        let videoID: String
        let kg: Double
        let date: Date
    }

    struct PersonalRecords {
        var mostCalories: WorkoutRecord?
        var longest: WorkoutRecord?
        var mostExercises: WorkoutRecord?
        /// Heaviest dumbbells per video, heaviest first.
        var heaviest: [Heaviest] = []

        var isEmpty: Bool { mostCalories == nil && longest == nil && mostExercises == nil && heaviest.isEmpty }
    }

    enum RecordKind: Hashable { case mostCalories, longest, mostExercises, heaviest }

    static func personalRecords(_ records: [WorkoutRecord]) -> PersonalRecords {
        var best = PersonalRecords()
        // Ties go to the earliest: the first time it was reached.
        let ordered = records.sorted { $0.start < $1.start }
        func first<T: Comparable>(withMost key: (WorkoutRecord) -> T?) -> WorkoutRecord? {
            ordered.reduce(nil as WorkoutRecord?) { best, r in
                guard let v = key(r) else { return best }
                guard let b = best, let bv = key(b) else { return r }
                return v > bv ? r : b
            }
        }
        best.mostCalories = first(withMost: \.activeEnergy)
        // Walks run far longer than the videos, so only video workouts compete for longest.
        best.longest = first(withMost: { (r: WorkoutRecord) -> Double? in r.kind == .walk ? nil : r.duration })
        best.mostExercises = first(withMost: \.exercisesDone)
        var heaviest: [String: Heaviest] = [:]
        for r in ordered {
            guard let id = r.videoID, let kg = r.dumbbellKg else { continue }
            if kg > (heaviest[id]?.kg ?? 0) { heaviest[id] = Heaviest(videoID: id, kg: kg, date: r.start) }
        }
        best.heaviest = heaviest.values.sorted { ($0.kg, $1.videoID) > ($1.kg, $0.videoID) }
        return best
    }

    /// The records `record` beats (not just equals) among the workouts before it.
    /// Nothing for the very first workout.
    static func newRecords(for record: WorkoutRecord, history: [WorkoutRecord]) -> Set<RecordKind> {
        let others = history.filter { $0.id != record.id && $0.start < record.start }
        guard !others.isEmpty else { return [] }
        var result: Set<RecordKind> = []
        if let k = record.activeEnergy, k > (others.compactMap(\.activeEnergy).max() ?? .infinity) { result.insert(.mostCalories) }
        if record.kind != .walk,
           record.duration > (others.filter { $0.kind != .walk }.map(\.duration).max() ?? .infinity) {
            result.insert(.longest)
        }
        if let n = record.exercisesDone, n > (others.compactMap(\.exercisesDone).max() ?? .max) { result.insert(.mostExercises) }
        if let kg = record.dumbbellKg, let id = record.videoID,
           kg > (others.filter { $0.videoID == id }.compactMap(\.dumbbellKg).max() ?? .infinity) {
            result.insert(.heaviest)
        }
        return result
    }
}

extension Double {
    func rounded(toPlaces places: Int) -> Double {
        let f = pow(10, Double(places))
        return (self * f).rounded() / f
    }
}
