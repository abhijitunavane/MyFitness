import Foundation

/// One exercise of a finished workout: heart rate from the watch, dumbbell weight from the phone's
/// summary, how long it was done (for the muscle map). Kept on `WorkoutRecord.exercises`, merged by
/// exercise number.
struct ExerciseResult: Codable, Hashable {
    var name: String
    var exerciseNumber: Int
    var averageHeartRate: Double?
    var peakHeartRate: Double?
    var kg: Double?
    /// Seconds the exercise was done (pauses left out); nil in records from before 10 Dec 2026.
    var seconds: TimeInterval?
    /// Its length in the plan.
    var plannedSeconds: TimeInterval?

    init(name: String, exerciseNumber: Int, averageHeartRate: Double? = nil, peakHeartRate: Double? = nil,
         kg: Double? = nil, seconds: TimeInterval? = nil, plannedSeconds: TimeInterval? = nil) {
        self.name = name
        self.exerciseNumber = exerciseNumber
        self.averageHeartRate = averageHeartRate
        self.peakHeartRate = peakHeartRate
        self.kg = kg
        self.seconds = seconds
        self.plannedSeconds = plannedSeconds
    }

    /// `other`'s values win where it has them; of two times the longer stands (the other device may
    /// have joined late).
    func merging(_ other: ExerciseResult) -> ExerciseResult {
        var r = self
        r.averageHeartRate = other.averageHeartRate ?? averageHeartRate
        r.peakHeartRate = other.peakHeartRate ?? peakHeartRate
        r.kg = other.kg ?? kg
        r.seconds = [seconds, other.seconds].compactMap { $0 }.max()
        r.plannedSeconds = other.plannedSeconds ?? plannedSeconds
        return r
    }

    /// The half-length rule, the one place it lives: done when at least half the planned length was
    /// done. An unknown length is never done.
    static func isDone(seconds: TimeInterval, planned: TimeInterval?) -> Bool {
        guard let planned, planned > 0 else { return false }
        return seconds >= planned / 2
    }

    /// Each recorded exercise with its seconds and planned length, in exercise order. The time is capped
    /// at the planned length: a clock that ran on while the phone was locked doesn't make 10 minutes of squats.
    static func timed(_ segments: [RecordedSegment], timeline: WorkoutTimeline) -> [ExerciseResult] {
        let planned = Dictionary(timeline.segments.filter { $0.kind == .work }.map { ($0.exerciseNumber, $0.duration) }) { a, _ in a }
        var names: [Int: String] = [:]
        var seconds: [Int: TimeInterval] = [:]
        for s in segments {
            names[s.exerciseNumber] = s.name
            seconds[s.exerciseNumber, default: 0] += s.end.timeIntervalSince(s.start)
        }
        return seconds.keys.sorted().map { n in
            let done = seconds[n] ?? 0
            return ExerciseResult(name: names[n] ?? "", exerciseNumber: n, seconds: planned[n].map { min(done, $0) } ?? done,
                                  plannedSeconds: planned[n])
        }
    }

    /// Both lists by exercise number, in exercise order; nil when neither has any.
    static func merge(_ a: [ExerciseResult]?, _ b: [ExerciseResult]?) -> [ExerciseResult]? {
        guard a != nil || b != nil else { return nil }
        var byNumber: [Int: ExerciseResult] = [:]
        for r in a ?? [] { byNumber[r.exerciseNumber] = r }
        for r in b ?? [] { byNumber[r.exerciseNumber] = byNumber[r.exerciseNumber].map { $0.merging(r) } ?? r }
        return byNumber.values.sorted { $0.exerciseNumber < $1.exerciseNumber }
    }
}

/// The heart rate readings of a workout, turned into each exercise's average and peak.
struct HeartRateTrack {
    /// Heart rate lags the effort: readings this long after an exercise ends still count for it.
    static let lag: TimeInterval = 5
    private(set) var samples: [(date: Date, bpm: Double)] = []

    mutating func add(_ bpm: Double, at date: Date) { samples.append((date, bpm)) }

    /// Each exercise's heart rate and, given the timeline, its seconds and planned length.
    func results(for segments: [RecordedSegment], timeline: WorkoutTimeline? = nil) -> [ExerciseResult] {
        var names: [Int: String] = [:]
        var readings: [Int: [Double]] = [:]
        for s in segments {
            names[s.exerciseNumber] = s.name
            let end = s.end.addingTimeInterval(Self.lag)
            readings[s.exerciseNumber, default: []] += samples.filter { $0.date >= s.start && $0.date <= end }.map(\.bpm)
        }
        let heart = readings.compactMap { n, bpms -> ExerciseResult? in
            guard let peak = bpms.max() else { return nil }
            let avg = (bpms.reduce(0, +) / Double(bpms.count)).rounded()
            return ExerciseResult(name: names[n] ?? "", exerciseNumber: n, averageHeartRate: avg, peakHeartRate: peak.rounded())
        }
        .sorted { $0.exerciseNumber < $1.exerciseNumber }
        guard let timeline else { return heart }
        return ExerciseResult.merge(ExerciseResult.timed(segments, timeline: timeline), heart) ?? []
    }
}

extension WorkoutRecord {
    /// The exercises with the highest peak heart rate.
    func hardestMoves(limit: Int = 3) -> [ExerciseResult] {
        (exercises ?? []).filter { $0.peakHeartRate != nil }
            .sorted { ($0.peakHeartRate ?? 0, $0.averageHeartRate ?? 0) > ($1.peakHeartRate ?? 0, $1.averageHeartRate ?? 0) }
            .prefix(limit).map { $0 }
    }
}

/// Per-exercise dumbbell weights for the summary.
enum ExerciseWeights {
    /// The workout's exercises (not the cool-down), each at its own weight: the one picked in the
    /// editor, else this phase's in a pair you own. 0 kg means the exercise is done without dumbbells.
    /// `recordedKg`: the weight already logged for the workout (turned on the watch), which a Plan row
    /// takes instead of the plan's.
    static func initial(_ timeline: WorkoutTimeline, planKg: Double, dumbbells: DumbbellSet,
                        recordedKg: Double? = nil, skipping: Set<Int> = []) -> [ExerciseResult] {
        let planKg = recordedKg ?? planKg
        var seen = Set<Int>()
        return timeline.segments.filter { $0.kind == .work && $0.block != "Cool-down" && !skipping.contains($0.exerciseNumber) }
            .compactMap { s in
            guard seen.insert(s.exerciseNumber).inserted else { return nil }
            let kg = timeline.plannedKg(exercise: s.exerciseNumber, planKg: planKg, dumbbells: dumbbells) ?? 0
            return ExerciseResult(name: s.name, exerciseNumber: s.exerciseNumber, kg: kg)
        }
    }

    /// "Same for all": every exercise at `kg`, except those done without dumbbells.
    static func setAll(_ list: [ExerciseResult], to kg: Double, keepingAtZero: Set<Int>) -> [ExerciseResult] {
        list.map { var e = $0; e.kg = keepingAtZero.contains(e.exerciseNumber) ? 0 : kg; return e }
    }

    /// Only the exercises recorded as done, when the phone or watch recorded them: at least half their
    /// length, or with a heart rate from the watch.
    static func toSave(_ list: [ExerciseResult], done: [ExerciseResult]?) -> [ExerciseResult] {
        guard let done, !done.isEmpty else { return list }
        let numbers = Set(done.filter { e in
            e.averageHeartRate != nil || ExerciseResult.isDone(seconds: e.seconds ?? 0, planned: e.plannedSeconds)
        }.map(\.exerciseNumber))
        return list.filter { numbers.contains($0.exerciseNumber) }
    }

    /// The weight used for the most exercises (the heavier on a tie); nil with no dumbbells at all.
    static func mostUsed(_ list: [ExerciseResult]) -> Double? {
        let counts = Dictionary(grouping: list.compactMap(\.kg).filter { $0 > 0 }, by: { $0 }).mapValues(\.count)
        return counts.max { ($0.value, $0.key) < ($1.value, $1.key) }?.key
    }
}
