import Foundation

/// What the muscle map shows for a period: each muscle's colour level, a ranked list, the untrained
/// muscles and the time that couldn't be mapped. Built from the workout log.
struct MuscleReport {
    enum Period: String, CaseIterable, Identifiable {
        case thisWeek, last7Days, fourWeeks

        var id: String { rawValue }

        var title: String {
            switch self {
            case .thisWeek: "This week"
            case .last7Days: "Last 7 days"
            case .fourWeeks: "4 weeks"
            }
        }

        /// How many plan weeks the colours are judged against.
        var weeks: Double { self == .fourWeeks ? 4 : 1 }

        /// This week runs Monday to Sunday; the last 7 days end tonight; 4 weeks are this week and the
        /// three before.
        func interval(now: Date, calendar: Calendar) -> DateInterval {
            let week = MuscleVolume.week(containing: now, calendar: calendar)
            switch self {
            case .thisWeek:
                return week
            case .last7Days:
                let end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now
                let start = calendar.date(byAdding: .day, value: -7, to: end) ?? now
                return DateInterval(start: start, end: end)
            case .fourWeeks:
                let start = calendar.date(byAdding: .day, value: -21, to: week.start) ?? week.start
                return DateInterval(start: start, end: week.end)
            }
        }
    }

    struct Row: Hashable, Identifiable {
        var muscle: MuscleID
        var minutes: Double
        var sets: Double
        var id: MuscleID { muscle }
    }

    let volume: MuscleVolume
    let levels: [MuscleID: Int]

    /// The sessions behind a set of records: walks and records with nothing to go on are left out.
    static func sessions(_ records: [WorkoutRecord], timeline: (String) -> WorkoutTimeline?,
                         skipped: (String) -> Set<Int>) -> [MuscleSession] {
        records.compactMap { r in
            MuscleSession(record: r, timeline: r.videoID.flatMap(timeline), alwaysSkipped: r.videoID.map(skipped) ?? [])
        }
    }

    init(records: [WorkoutRecord], period: Period, now: Date, calendar: Calendar,
         timeline: (String) -> WorkoutTimeline?, skipped: (String) -> Set<Int>,
         resolver: MuscleResolver, levels scale: MuscleLevels) {
        let interval = period.interval(now: now, calendar: calendar)
        let inPeriod = records.filter { interval.start <= $0.start && $0.start < interval.end }
        volume = MuscleVolume(sessions: Self.sessions(inPeriod, timeline: timeline, skipped: skipped), resolver: resolver)
        levels = scale.levels(of: volume, weeks: period.weeks)
    }

    var trainedCount: Int { MuscleID.allCases.count - untrained.count }
    var untrained: [MuscleID] { volume.untrained }
    var unmappedSeconds: TimeInterval { volume.unmappedSeconds }
    var unmappedNames: [String] { volume.unmappedNames }
    var estimated: Bool { volume.estimated }
    var isEmpty: Bool { volume.load.isEmpty && volume.stretched.isEmpty && volume.unmappedSeconds == 0 }

    /// Trained muscles, most minutes first (map order on a tie).
    var rows: [Row] {
        MuscleID.allCases.compactMap { m -> Row? in
            guard let load = volume.load[m], load > 0 else { return nil }
            return Row(muscle: m, minutes: load, sets: volume.sets[m] ?? 0)
        }
        .enumerated().sorted { a, b in
            a.element.minutes != b.element.minutes ? a.element.minutes > b.element.minutes : a.offset < b.offset
        }
        .map(\.element)
    }

    /// The line under the 3D body for a tapped muscle: "Quads: 24 min · 3 sets", "Calves: not trained yet".
    func line(for muscle: MuscleID) -> String {
        guard let row = rows.first(where: { $0.muscle == muscle }) else { return "\(muscle.title): not trained yet" }
        let minutes = max(1, Int(row.minutes.rounded()))
        let sets = Int(row.sets.rounded())
        guard sets > 0 else { return "\(muscle.title): \(minutes) min" }
        return "\(muscle.title): \(minutes) min · \(sets) \(sets == 1 ? "set" : "sets")"
    }
}

/// "Today's muscles" on a workout's summary: what this workout worked, and how the week stands.
struct WorkoutMuscles {
    /// The workout's own colours, judged against one plan day (a fifth of the plan week).
    let levels: [MuscleID: Int]
    /// Up to three muscles this workout worked most.
    let most: [MuscleID]
    /// Muscles this workout trained for the first time this week.
    let newThisWeek: [MuscleID]
    /// Muscles trained this week, this workout included.
    let weekTrained: Int
    /// Muscles not yet trained this week.
    let stillToDo: [MuscleID]

    static let planDay = 0.2

    init?(record: WorkoutRecord, allRecords: [WorkoutRecord], calendar: Calendar,
          timeline: (String) -> WorkoutTimeline?, skipped: (String) -> Set<Int>,
          resolver: MuscleResolver, levels scale: MuscleLevels) {
        guard let session = MuscleReport.sessions([record], timeline: timeline, skipped: skipped).first else { return nil }
        let own = MuscleVolume(sessions: [session], resolver: resolver)
        guard !own.load.isEmpty else { return nil }
        levels = scale.levels(of: own, weeks: Self.planDay)
        most = Array(own.load.filter { $0.value > 0 }
            .sorted { $0.value != $1.value ? $0.value > $1.value : $0.key.order < $1.key.order }
            .prefix(3).map(\.key))
        let week = MuscleVolume.week(containing: record.start, calendar: calendar)
        let before = MuscleReport.sessions(allRecords.filter { week.contains($0.start) && $0.id != record.id && $0.start < record.start },
                                           timeline: timeline, skipped: skipped)
        let earlier = MuscleVolume(sessions: before, resolver: resolver)
        let sofar = MuscleVolume(sessions: before + [session], resolver: resolver)
        newThisWeek = MuscleID.allCases.filter { (own.load[$0] ?? 0) > 0 && (earlier.load[$0] ?? 0) <= 0 }
        stillToDo = sofar.untrained
        weekTrained = MuscleID.allCases.count - stillToDo.count
    }

    /// "quads, glutes, abs"
    static func list(_ muscles: [MuscleID]) -> String {
        muscles.map { $0.title.lowercased() }.joined(separator: ", ")
    }
}

extension MuscleID {
    /// Position in the map's order.
    var order: Int { Self.allCases.firstIndex(of: self) ?? 0 }
}
