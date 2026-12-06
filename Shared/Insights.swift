import Foundation

/// The maths behind the Progress tab's insights: heart rate on the same video over time and
/// personal records.
enum Insights {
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
