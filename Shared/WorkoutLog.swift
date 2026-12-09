import Combine
import Foundation

/// One finished workout, as kept in the phone's log and exported to CSV.
/// The phone and the watch each write what they know under the same `id`
/// (the snapshot's workoutID); `merging` combines the two.
struct WorkoutRecord: Codable, Identifiable, Hashable {
    enum Kind: String, Codable, CaseIterable {
        case video, timer, walk
    }

    let id: UUID
    var kind: Kind
    var videoID: String?
    var title: String
    var start: Date
    var duration: TimeInterval
    var exercisesDone: Int?
    var exerciseCount: Int?
    var activeEnergy: Double?
    var averageHeartRate: Double?
    var dumbbellKg: Double?
    /// Each exercise's heart rate (from the watch) and dumbbell weight (from the summary); nil in
    /// records from before 9 Dec 2026.
    var exercises: [ExerciseResult]?

    /// `other`'s values win where it has them; nothing known is wiped by a nil.
    func merging(_ other: WorkoutRecord) -> WorkoutRecord {
        var r = self
        if other.duration > 0 { r.duration = other.duration }
        r.exercisesDone = other.exercisesDone ?? exercisesDone
        r.exerciseCount = other.exerciseCount ?? exerciseCount
        r.activeEnergy = other.activeEnergy ?? activeEnergy
        r.averageHeartRate = other.averageHeartRate ?? averageHeartRate
        r.dumbbellKg = other.dumbbellKg ?? dumbbellKg
        r.exercises = ExerciseResult.merge(exercises, other.exercises)
        if r.videoID == nil { r.videoID = other.videoID }
        return r
    }

    /// Opening a video and closing it again isn't a workout.
    var isWorthKeeping: Bool {
        if let done = exercisesDone { return done >= 1 }
        return duration >= Self.minimumUntimedDuration
    }

    static let minimumUntimedDuration: TimeInterval = 60

    // MARK: WatchConnectivity (transferUserInfo)

    private static let userInfoKey = "workoutRecord"

    var userInfo: [String: Any] {
        [Self.userInfoKey: (try? JSONEncoder().encode(self)) ?? Data()]
    }

    init?(userInfo: [String: Any]) {
        guard let data = userInfo[Self.userInfoKey] as? Data,
              let r = try? JSONDecoder().decode(WorkoutRecord.self, from: data) else { return nil }
        self = r
    }

    init(id: UUID, kind: Kind, videoID: String?, title: String, start: Date, duration: TimeInterval,
         exercisesDone: Int?, exerciseCount: Int?, activeEnergy: Double?, averageHeartRate: Double?,
         dumbbellKg: Double?) {
        self.id = id
        self.kind = kind
        self.videoID = videoID
        self.title = title
        self.start = start
        self.duration = duration
        self.exercisesDone = exercisesDone
        self.exerciseCount = exerciseCount
        self.activeEnergy = activeEnergy
        self.averageHeartRate = averageHeartRate
        self.dumbbellKg = dumbbellKg
    }
}

/// The phone's list of finished workouts, newest first, saved as JSON in Application Support.
final class WorkoutLog: ObservableObject {
    static let shared = WorkoutLog(fileURL: defaultURL)

    @Published private(set) var records: [WorkoutRecord] = []
    private let fileURL: URL

    init(fileURL: URL) {
        self.fileURL = fileURL
        if let data = try? Data(contentsOf: fileURL),
           let stored = try? JSONDecoder().decode([WorkoutRecord].self, from: data) {
            records = stored.sorted { $0.start > $1.start }
        }
    }

    func upsert(_ record: WorkoutRecord) {
        if let i = records.firstIndex(where: { $0.id == record.id }) {
            records[i] = records[i].merging(record)
        } else {
            records.append(record)
        }
        records.sort { $0.start > $1.start }
        save()
    }

    /// The weight the user picked after the workout; nil clears it.
    func setDumbbellKg(_ kg: Double?, for id: UUID) {
        guard let i = records.firstIndex(where: { $0.id == id }) else { return }
        records[i].dumbbellKg = kg
        save()
    }

    func delete(_ id: UUID) {
        records.removeAll { $0.id == id }
        save()
    }

    func record(_ id: UUID) -> WorkoutRecord? { records.first { $0.id == id } }

    func records(on day: Date, calendar: Calendar = .current) -> [WorkoutRecord] {
        records.filter { calendar.isDate($0.start, inSameDayAs: day) }
    }

    /// The weight last used for this video, to suggest next time.
    /// Each exercise's newest weight on this video, by exercise number.
    func lastExerciseKg(videoID: String) -> [Int: Double] {
        var out: [Int: Double] = [:]
        for r in records where r.videoID == videoID {           // newest first
            for e in r.exercises ?? [] where out[e.exerciseNumber] == nil { if let kg = e.kg { out[e.exerciseNumber] = kg } }
        }
        return out
    }

    /// The weights picked in the summary, merged into what the watch sent.
    func setExerciseWeights(_ weights: [ExerciseResult], for id: UUID) {
        guard let i = records.firstIndex(where: { $0.id == id }) else { return }
        records[i].exercises = ExerciseResult.merge(records[i].exercises, weights)
        save()
    }

    func lastDumbbellKg(videoID: String) -> Double? {
        records.first { $0.videoID == videoID && $0.dumbbellKg != nil }?.dumbbellKg
    }

    private func save() {
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            try JSONEncoder().encode(records).write(to: fileURL, options: .atomic)
        } catch {
            assertionFailure("Couldn't save the workout log: \(error)")
        }
    }

    private static var defaultURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return dir.appendingPathComponent("workouts.json")
    }

    // MARK: CSV export

    static let csvHeader = "Date,Time,Workout,Kind,Minutes,Exercises,Active kcal,Avg heart rate,Dumbbells (kg)"

    static func csv(_ records: [WorkoutRecord], calendar: Calendar = .current) -> String {
        let date = DateFormatter()
        date.calendar = calendar
        date.timeZone = calendar.timeZone
        date.locale = Locale(identifier: "en_US_POSIX")
        date.dateFormat = "yyyy-MM-dd"
        let time = DateFormatter()
        time.calendar = calendar
        time.timeZone = calendar.timeZone
        time.locale = Locale(identifier: "en_US_POSIX")
        time.dateFormat = "HH:mm"

        func whole(_ v: Double?) -> String { v.map { String(Int($0.rounded())) } ?? "" }
        let rows = records.map { r -> String in
            let exercises: String
            if let done = r.exercisesDone, let total = r.exerciseCount { exercises = "\(done)/\(total)" }
            else { exercises = r.exercisesDone.map(String.init) ?? "" }
            return [date.string(from: r.start), time.string(from: r.start), quoted(r.title), r.kind.rawValue,
                    whole(r.duration / 60), exercises, whole(r.activeEnergy), whole(r.averageHeartRate),
                    r.dumbbellKg.map(DumbbellWeight.number) ?? ""].joined(separator: ",")
        }
        return ([csvHeader] + rows).joined(separator: "\n") + "\n"
    }

    private static func quoted(_ field: String) -> String {
        guard field.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" }) else { return field }
        return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}

/// Dumbbell weights are picked in half-kilo steps.
enum DumbbellWeight {
    static let step = 0.5
    static let maximum = 30.0

    static func clamped(_ kg: Double) -> Double {
        min(max((kg / step).rounded() * step, 0), maximum)
    }

    /// "4" or "4.5": no needless decimals.
    static func number(_ kg: Double) -> String {
        kg == kg.rounded() ? String(Int(kg)) : String(format: "%.1f", kg)
    }

    static func text(_ kg: Double) -> String { "\(number(kg)) kg" }
}

extension WorkoutTimeline {
    /// Exercises done for at least half their length (pieces of one exercise add up), each once.
    func exercisesDone(_ segments: [RecordedSegment]) -> Int {
        var seconds: [Int: TimeInterval] = [:]
        for s in segments { seconds[s.exerciseNumber, default: 0] += s.end.timeIntervalSince(s.start) }
        let lengths = Dictionary(self.segments.filter { $0.kind == .work }.map { ($0.exerciseNumber, $0.duration) },
                                 uniquingKeysWith: { a, _ in a })
        return seconds.filter { n, done in done >= (lengths[n] ?? .infinity) / 2 }.count
    }
}

extension WorkoutRecord {
    /// What one device knows about a finished video workout (or one run as a timer on the watch).
    static func video(id: UUID, timeline: WorkoutTimeline, start: Date, end: Date,
                      segments: [RecordedSegment], kind: Kind = .video) -> WorkoutRecord {
        WorkoutRecord(id: id, kind: kind, videoID: timeline.videoID, title: timeline.title, start: start,
                      duration: end.timeIntervalSince(start), exercisesDone: timeline.exercisesDone(segments),
                      exerciseCount: timeline.exerciseCount, activeEnergy: nil, averageHeartRate: nil,
                      dumbbellKg: nil)
    }
}
