import Foundation

/// What the Live Activity (lock screen and Dynamic Island) shows during a video workout.
/// Plain data, so the rules are tested here; `WorkoutActivityAttributes` wraps it for ActivityKit.
struct WorkoutActivityState: Codable, Hashable {
    enum Phase: String, Codable, Hashable { case work, rest, finished }

    var title: String
    var phase: Phase
    /// 1-based number of the exercise being done or coming up; 0 when finished.
    var exercise: Int
    var exerciseCount: Int
    var next: String?
    /// When the segment ends; the system counts down to it, so no update is needed every second.
    var endsAt: Date
    /// Seconds left, frozen, while paused (the countdown can't run then).
    var pausedRemaining: Double?

    init(_ timeline: WorkoutTimeline, time: Double, isPlaying: Bool, now: Date, skipping: Set<Int> = []) {
        let pos = timeline.position(at: time, skipping: skipping)
        exerciseCount = timeline.exerciseCount
        next = pos.next?.name
        switch pos.phase {
        case .intro:
            title = "Get ready"
            phase = .rest
            exercise = pos.next?.exerciseNumber ?? 1
        case .segment:
            let seg = pos.segment!
            if seg.kind == .work {
                title = seg.name
                phase = .work
                exercise = seg.exerciseNumber
            } else {
                title = "Rest"
                phase = .rest
                exercise = pos.next?.exerciseNumber ?? seg.exerciseNumber
            }
        case .finished:
            title = "Done"
            phase = .finished
            exercise = 0
            next = nil
        }
        let remaining = pos.phase == .finished ? 0 : pos.remaining
        endsAt = now.addingTimeInterval(remaining)
        pausedRemaining = isPlaying || pos.phase == .finished ? nil : remaining
    }

    /// The same moment, frozen: sent when the app goes to the background, where the video pauses
    /// and the app can't send updates, so the lock screen doesn't count down past it.
    func paused(at now: Date) -> WorkoutActivityState {
        guard phase != .finished, pausedRemaining == nil else { return self }
        var s = self
        s.pausedRemaining = max(0, endsAt.timeIntervalSince(now))
        return s
    }

    /// The Resume button: shown until the workout is finished. The card is only seen while
    /// MyFitness is in the background, where the video is paused.
    var showsResume: Bool { phase != .finished }

    /// Frozen mid-workout (the video is paused).
    var isPaused: Bool { pausedRemaining != nil && phase != .finished }

    /// Whether this is worth sending: ActivityKit limits how often an activity can be updated,
    /// so only a new segment, play/pause, or the end time drifting by over a second counts.
    func differsEnough(from old: WorkoutActivityState) -> Bool {
        if phase == .finished && old.phase == .finished { return false }
        if title != old.title || phase != old.phase || exercise != old.exercise || next != old.next { return true }
        if (pausedRemaining == nil) != (old.pausedRemaining == nil) { return true }
        if let p = pausedRemaining, let o = old.pausedRemaining { return abs(p - o) > 1 }
        return abs(endsAt.timeIntervalSince(old.endsAt)) > 1
    }
}

/// The Live Activity's Resume button: opens MyFitness at the workout and plays the video again.
enum WorkoutActivityLink {
    static let resume = URL(string: "myfitness://resume")!

    static func isResume(_ url: URL) -> Bool { url.scheme == resume.scheme && url.host == resume.host }
}

#if canImport(ActivityKit) && os(iOS)
import ActivityKit

struct WorkoutActivityAttributes: ActivityAttributes {
    typealias ContentState = WorkoutActivityState
    /// The workout's title, fixed for the whole activity.
    var workout: String
}
#endif

/// The picture shared after a workout: its title, its numbers and the streak.
struct ShareCard: Hashable {
    struct Stat: Hashable {
        let value: String
        let label: String
    }

    let title: String
    let date: Date
    let stats: [Stat]
    let footer: String?

    init(record: WorkoutRecord, streak: Int) {
        title = record.title
        date = record.start
        var stats = [Stat(value: record.duration.clockString, label: "time")]
        if let k = record.activeEnergy { stats.append(Stat(value: "\(Int(k.rounded()))", label: "kcal")) }
        if let hr = record.averageHeartRate { stats.append(Stat(value: "\(Int(hr.rounded()))", label: "avg bpm")) }
        if let done = record.exercisesDone, let total = record.exerciseCount {
            stats.append(Stat(value: "\(done)/\(total)", label: "exercises"))
        }
        if let kg = record.dumbbellKg { stats.append(Stat(value: DumbbellWeight.number(kg), label: "kg")) }
        self.stats = stats
        footer = streak > 1 ? "\(streak)-day streak" : nil
    }
}
