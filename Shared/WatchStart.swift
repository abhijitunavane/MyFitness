import Foundation

/// A video's workout run on the watch alone, as a timer: no video, same exercises and rests.
/// It makes the same snapshots the phone sends, so the watch's workout screens and HealthKit
/// recording work unchanged.
@MainActor
final class TimerWorkout {
    let timeline: WorkoutTimeline
    let workoutID = UUID()
    let startedAt: Date
    /// Exercises marked "always skip" on the phone for this video.
    let skipping: Set<Int>
    private let clock = PlaybackClock()

    init(timeline: WorkoutTimeline, now: Date, skipping: Set<Int> = []) {
        self.timeline = timeline
        self.skipping = skipping
        startedAt = now
        clock.videoFailed(now: now)      // no video: count by itself
    }

    func snapshot(at now: Date) -> WorkoutSnapshot {
        tick(now: now)
        return WorkoutSnapshot(videoID: timeline.videoID, time: clock.time, isPlaying: clock.isPlaying,
                               sentAt: now, workoutID: workoutID, skipped: skipping.sorted())
    }

    /// Skip, Back and Pause; marking "always skip" needs the phone, so it isn't offered here.
    func apply(_ command: WatchCommand, now: Date) {
        tick(now: now)
        if command == .togglePlay {
            // With this `now`, not the wall clock's (keeps it testable and exact).
            clock.isPlaying ? clock.pause(now: now) : clock.play(now: now)
        } else {
            clock.apply(command, timeline: timeline, skipping: skipping)
        }
    }

    func isFinished(at now: Date) -> Bool {
        tick(now: now)
        return clock.time >= (timeline.segments.last?.end ?? timeline.videoLength)
    }

    /// Advances the clock, jumping past an exercise on the skip list as soon as it starts.
    private func tick(now: Date) {
        clock.tick(now: now)
        if let target = timeline.autoSkipTarget(at: clock.time, skipping: skipping) { clock.seek(to: target) }
    }
}

extension WorkoutRecord {
    static func walk(id: UUID, brisk: Bool, start: Date, end: Date) -> WorkoutRecord {
        WorkoutRecord(id: id, kind: .walk, videoID: nil, title: brisk ? "Brisk walk" : "Easy walk", start: start,
                      duration: end.timeIntervalSince(start), exercisesDone: nil, exerciseCount: nil,
                      activeEnergy: nil, averageHeartRate: nil, dumbbellKg: nil)
    }
}

/// The watch asking the phone to open a video workout (the video plays on the phone).
struct OpenVideoRequest: Equatable {
    let videoID: String
    /// When the watch asked; a request queued while the phone was away can arrive much later.
    let sentAt: Date

    /// Older than this, a request is left alone: the moment has passed.
    static let maxAge: TimeInterval = 120

    private static let key = "openVideo"
    private static let sentAtKey = "openVideoSentAt"
    var message: [String: Any] { [Self.key: videoID, Self.sentAtKey: sentAt.timeIntervalSinceReferenceDate] }

    init(videoID: String, sentAt: Date = Date()) {
        self.videoID = videoID
        self.sentAt = sentAt
    }

    init?(message: [String: Any]) {
        guard let id = message[Self.key] as? String else { return nil }
        videoID = id
        // A watch app older than this field sent none: count it as just sent.
        sentAt = (message[Self.sentAtKey] as? Double).map(Date.init(timeIntervalSinceReferenceDate:)) ?? Date()
    }

    /// Whether to open it now: not if it's stale, never over a workout already playing, and not
    /// when this video's screen is already showing (either would close it and start again).
    func shouldOpen(now: Date, workoutInProgress: Bool, showing: String? = nil) -> Bool {
        !workoutInProgress && showing != videoID && now.timeIntervalSince(sentAt) <= Self.maxAge
    }
}

/// The watch's "Check iPhone" after asking the phone to open a video, shown for a short while.
struct PhoneAsk: Equatable {
    static let shownFor: TimeInterval = 20

    let videoID: String
    let at: Date

    func isWaiting(for videoID: String, at now: Date) -> Bool {
        videoID == self.videoID && now.timeIntervalSince(at) <= Self.shownFor
    }
}

/// The watch home's first page: today's workout from the routine, ready to start in one tap.
struct WatchToday: Equatable {
    enum Start: Equatable {
        case video(String)
        case walk(brisk: Bool)
        /// A rest day: an easy walk is offered.
        case rest
    }

    /// "TUESDAY · WEEK 2"
    let heading: String
    let title: String
    /// "3 kg · 35 min" for a workout with dumbbells, "28 min" without one, nil on a rest day.
    let detail: String?
    let start: Start
    /// Set in a planned lighter week (every 4th) on a day with dumbbells.
    var lighterWeek: LighterWeek? = nil

    struct LighterWeek: Equatable {
        let kg: Double
        let usualKg: Double
        var title: String {
            let under = usualKg - kg
            return "Dumbbells \(DumbbellWeight.text(kg)), " + (under == 1 ? "a kilo" : DumbbellWeight.text(under)) + " under usual"
        }
        var backTo: String { "Back to \(DumbbellWeight.text(usualKg)) on Monday." }
    }

    init(program: Program, workouts: [WorkoutTimeline], on date: Date) {
        // English like the rest of the app, whatever the device's language.
        let weekday = date.formatted(Date.FormatStyle(calendar: program.calendar, timeZone: program.calendar.timeZone)
            .locale(Locale(identifier: "en_US_POSIX")).weekday(.wide))
        heading = "\(weekday.uppercased()) · WEEK \(program.week(on: date))"
        switch program.plan(on: date) {
        case .video(let id):
            // A video deleted from the Library leaves a rest day (as the phone's routine does).
            if let t = workouts.first(where: { $0.videoID == id }) {
                title = t.title
                detail = program.workoutDetail(t, on: date)
                start = .video(id)
                if t.usesDumbbells, program.isLighterWeek(on: date) {
                    // The Monday after this program week (never a lighter week), maybe a new phase.
                    let weekStart = program.calendar.date(byAdding: .day, value: program.week(on: date) * 7,
                                                          to: program.calendar.startOfDay(for: program.start)) ?? date
                    let week = LighterWeek(kg: program.suggestedKg(on: date), usualKg: program.suggestedKg(on: weekStart))
                    // With pairs that can't go lighter, there's nothing to say.
                    if week.kg < week.usualKg { lighterWeek = week }
                }
                return
            }
            fallthrough
        case .easyWalkOrRest:
            title = "Rest day"
            detail = nil
            start = .rest
        case .briskWalk:
            title = "Brisk walk"
            detail = "45–60 min"
            start = .walk(brisk: true)
        }
    }

    /// Every other Library workout, for the "Other workouts" page.
    func others(_ workouts: [WorkoutTimeline]) -> [WorkoutTimeline] {
        guard case .video(let id) = start else { return workouts }
        return workouts.filter { $0.videoID != id }
    }
}

/// Links into the watch app from its complications.
enum WatchLink {
    /// The water complication: opens the Water page.
    static let water = URL(string: "myfitness://water")!

    static func opensWater(_ url: URL) -> Bool { url.scheme == water.scheme && url.host == water.host }
}
