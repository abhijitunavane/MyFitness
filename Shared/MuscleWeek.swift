import Foundation

/// One exercise of a workout as far as the muscle map cares: how long it was done, and how long it
/// should have been (nil for an estimate, which isn't held to the half rule).
struct MuscleExerciseDone: Hashable {
    var name: String
    var seconds: TimeInterval
    var plannedSeconds: TimeInterval?

    /// The half-length rule (`ExerciseResult.isDone`); an estimate, without a planned length, counts.
    var counts: Bool {
        guard let plannedSeconds else { return seconds > 0 }     // an estimate
        return ExerciseResult.isDone(seconds: seconds, planned: plannedSeconds)
    }
}

/// A workout's exercises for the muscle map.
struct MuscleSession: Hashable {
    var start: Date
    var exercises: [MuscleExerciseDone]
    /// From an old record without per-exercise times: every exercise at the share of the workout done.
    var estimated = false

    init(start: Date, exercises: [MuscleExerciseDone], estimated: Bool = false) {
        self.start = start
        self.exercises = exercises
        self.estimated = estimated
    }

    /// Walks give no session; an estimate needs the timeline. `recorded`: each exercise as recorded, by
    /// name, so a later edit of the workout doesn't move old seconds; a missing planned length comes from
    /// the timeline. Without them the session is estimated from `exercisesDone`, leaving out the
    /// exercises marked "always skip" (by number).
    init?(record: WorkoutRecord, timeline: WorkoutTimeline?, recorded: [MuscleExerciseDone]? = nil,
          alwaysSkipped: Set<Int> = []) {
        guard record.kind != .walk else { return nil }
        let works = timeline?.segments.filter { $0.kind == .work } ?? []
        start = record.start
        let timed = record.exercises?.compactMap { e in
            e.seconds.map { MuscleExerciseDone(name: e.name, seconds: $0, plannedSeconds: e.plannedSeconds) }
        }
        if let recorded = recorded ?? timed, !recorded.isEmpty {
            let planned = Dictionary(works.map { (MuscleResolver.normalise($0.name) + Self.sideKey($0.name), $0.duration) }) { a, _ in a }
            // Without a planned length the half rule can't be applied, so it isn't counted (as `exercisesDone`).
            exercises = recorded.compactMap { e in
                var e = e
                if e.plannedSeconds == nil { e.plannedSeconds = planned[MuscleResolver.normalise(e.name) + Self.sideKey(e.name)] }
                return e.plannedSeconds == nil ? nil : e
            }
            estimated = false
        } else {
            guard let timeline else { return nil }
            let kept = works.filter { !alwaysSkipped.contains($0.exerciseNumber) }
            let skippedCount = works.count - kept.count
            let count = (record.exerciseCount ?? timeline.exerciseCount) - skippedCount
            guard let done = record.exercisesDone, done > 0, count > 0 else { return nil }
            let share = min(1, Double(done) / Double(count))
            exercises = kept.map { MuscleExerciseDone(name: $0.name, seconds: $0.duration * share, plannedSeconds: nil) }
            estimated = true
        }
    }

    /// R and L are different exercises when looking up a planned length.
    private static func sideKey(_ name: String) -> String {
        switch MuscleResolver.side(of: name) {
        case .left: "|l"
        case .right: "|r"
        case nil: ""
        }
    }
}

/// How much each muscle worked over some sessions, in weighted work minutes.
struct MuscleVolume: Equatable {
    var load: [MuscleID: Double] = [:]
    /// Exercises with the muscle at weight ≥ .5; a one-sided exercise gives half a set.
    var sets: [MuscleID: Double] = [:]
    var stretched: Set<MuscleID> = []
    /// Time spent on exercises whose muscles aren't known.
    var unmappedSeconds: TimeInterval = 0
    /// Their names, once each, in the order first met.
    var unmappedNames: [String] = []
    var estimated = false

    /// Cardio moves count at half: light, fast, mostly the heart.
    static func kindFactor(_ kind: MuscleKind) -> Double {
        switch kind {
        case .work: 1
        case .cardio: 0.5
        case .stretch, .none: 0
        }
    }

    init(load: [MuscleID: Double] = [:]) { self.load = load }

    init(sessions: [MuscleSession], resolver: MuscleResolver, in period: DateInterval? = nil) {
        for s in sessions where period.map({ $0.start <= s.start && s.start < $0.end }) ?? true {
            if s.estimated { estimated = true }
            for e in s.exercises where e.counts {
                let r = resolver.resolve(e.name)
                guard let muscles = r.muscles else {
                    unmappedSeconds += e.seconds
                    if !unmappedNames.contains(e.name) { unmappedNames.append(e.name) }
                    continue
                }
                if muscles.kind == .stretch {
                    stretched.formUnion(muscles.muscles.map(\.id))
                    continue
                }
                let factor = Self.kindFactor(muscles.kind)
                guard factor > 0 else { continue }
                for m in muscles.muscles {
                    let credit = r.credit(for: m.id)
                    load[m.id, default: 0] += e.seconds / 60 * credit * factor
                    if m.weight >= 0.5 { sets[m.id, default: 0] += credit / m.weight }
                }
            }
        }
    }

    /// Muscles with no load, in the map's order.
    var untrained: [MuscleID] { MuscleID.allCases.filter { (load[$0] ?? 0) <= 0 } }

    /// Monday to Sunday around `date`.
    static func week(containing date: Date, calendar: Calendar) -> DateInterval {
        var c = calendar
        c.firstWeekday = 2
        return c.dateInterval(of: .weekOfYear, for: date) ?? DateInterval(start: date, duration: 7 * 86_400)
    }

    /// The default plan done in full: Mon, Wed, Fri `bodyweight`; Tue, Thu `weights`. The colour scale
    /// is set against it, so the map means something for a HIIT routine.
    static func reference(bodyweight: WorkoutTimeline, weights: WorkoutTimeline, resolver: MuscleResolver) -> MuscleVolume {
        func full(_ t: WorkoutTimeline) -> MuscleSession {
            MuscleSession(start: .distantPast, exercises: t.segments.filter { $0.kind == .work }
                .map { MuscleExerciseDone(name: $0.name, seconds: $0.duration, plannedSeconds: $0.duration) })
        }
        let a = full(bodyweight), b = full(weights)
        return MuscleVolume(sessions: [a, b, a, b, a], resolver: resolver)
    }
}

/// The five colour steps of the map: 0 untrained … 4 at or above the plan week.
struct MuscleLevels: Equatable {
    let reference: MuscleVolume
    private let floor: Double

    init(reference: MuscleVolume) {
        self.reference = reference
        let positive = reference.load.values.filter { $0 > 0 }.sorted()
        floor = positive.isEmpty ? 1 : positive[positive.count / 2] / 4
    }

    /// The load that counts as full for a muscle: its plan-week load, but at least a quarter of the
    /// median, so a muscle the plan barely trains doesn't turn full lime after one set.
    func full(for id: MuscleID) -> Double { max(reference.load[id] ?? 0, floor) }

    /// `weeks`: how many plan weeks the load is judged against (4 for four weeks, 0.2 for one workout).
    func level(for id: MuscleID, load: Double?, weeks: Double = 1) -> Int {
        guard let load, load > 0 else { return 0 }
        let ratio = load / (full(for: id) * weeks)
        if ratio >= 1 - 1e-9 { return 4 }
        if ratio >= 0.5 { return 3 }
        if ratio >= 0.25 { return 2 }
        return 1
    }

    func levels(of volume: MuscleVolume, weeks: Double = 1) -> [MuscleID: Int] {
        Dictionary(uniqueKeysWithValues: MuscleID.allCases.map { ($0, level(for: $0, load: volume.load[$0], weeks: weeks)) })
    }
}
