import Foundation

/// What the phone tells the watch: enough for the watch to know where the workout is,
/// and to keep counting smoothly between messages.
struct WorkoutSnapshot: Codable, Equatable {
    let videoID: String
    let time: Double
    let isPlaying: Bool
    let sentAt: Date
    /// One per opening of the player, so the watch can tell workouts apart.
    let workoutID: UUID
    /// Exercise numbers marked "always skip" for this video, so the watch's "Next" matches the phone.
    let skipped: [Int]

    /// Video time now, assuming playback carried on since `sentAt`. Never earlier than `time`,
    /// so a watch clock that's slightly behind the phone's can't run the countdown backwards.
    func estimatedTime(at now: Date) -> Double {
        guard isPlaying else { return time }
        return time + max(0, now.timeIntervalSince(sentAt))
    }

    /// Live messages and the application context can arrive out of order: only a newer one replaces.
    func supersedes(_ current: WorkoutSnapshot?) -> Bool {
        guard let current else { return true }
        return sentAt >= current.sentAt
    }

    /// The phone refreshes every few seconds while the player is open, so a snapshot this old was
    /// left behind (say, by a phone app that was killed) and shouldn't bring back an old workout.
    static let maxAge: TimeInterval = 10 * 60

    func isStale(at now: Date) -> Bool { now.timeIntervalSince(sentAt) > Self.maxAge }

    // WatchConnectivity messages are property-list dictionaries; the snapshot travels as JSON data.
    private static let key = "snapshot"

    var message: [String: Any] {
        [Self.key: (try? JSONEncoder().encode(self)) ?? Data()]
    }

    init(videoID: String, time: Double, isPlaying: Bool, sentAt: Date,
         workoutID: UUID = WorkoutSnapshot.unidentified, skipped: [Int] = []) {
        self.videoID = videoID
        self.time = time
        self.isPlaying = isPlaying
        self.sentAt = sentAt
        self.workoutID = workoutID
        self.skipped = skipped
    }

    /// For tests and previews that don't care which workout it is.
    static let unidentified = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0))

    init?(message: [String: Any]) {
        guard let data = message[Self.key] as? Data,
              let s = try? JSONDecoder().decode(WorkoutSnapshot.self, from: data) else { return nil }
        self = s
    }
}

/// Decides when the phone sends a new snapshot: at once for anything the watch can't predict
/// (play/pause, a seek, another video), otherwise only every `refreshInterval` to correct drift.
enum SnapshotThrottle {
    static let refreshInterval: TimeInterval = 5
    /// How far the watch's estimate may be off before it counts as a seek.
    static let jumpThreshold: Double = 1

    static func shouldSend(_ new: WorkoutSnapshot, lastSent: WorkoutSnapshot?) -> Bool {
        guard let last = lastSent else { return true }
        if new.videoID != last.videoID || new.isPlaying != last.isPlaying
            || new.workoutID != last.workoutID || new.skipped != last.skipped { return true }
        if abs(new.time - last.estimatedTime(at: new.sentAt)) > jumpThreshold { return true }
        return new.sentAt.timeIntervalSince(last.sentAt) >= refreshInterval
    }
}

/// The phone closed the player: the watch goes back to waiting.
enum WorkoutEnded {
    private static let key = "ended"
    static let message: [String: Any] = [key: true]
    static func matches(_ message: [String: Any]) -> Bool { message[key] as? Bool == true }
}

/// What the watch asks the phone to do.
enum WatchCommand: String, Codable, CaseIterable {
    case skip, back, togglePlay
    /// Skip the current exercise now and in every future workout of this video.
    case alwaysSkip
    /// Finish the workout: the phone closes the player, which ends the watch's workout.
    case end

    private static let key = "command"
    var message: [String: Any] { [Self.key: rawValue] }

    init?(message: [String: Any]) {
        guard let raw = message[Self.key] as? String, let c = WatchCommand(rawValue: raw) else { return nil }
        self = c
    }
}

extension PlaybackClock {
    /// Applies a command from the watch using the same Skip/Back rules as the phone's buttons.
    /// `alwaysSkip` and `end` need the player screen (the skip list, closing), so they're handled there.
    func apply(_ command: WatchCommand, timeline: WorkoutTimeline, skipping skipped: Set<Int> = []) {
        switch command {
        case .skip: if let t = timeline.skipTarget(from: time, skipping: skipped) { seek(to: t) }
        case .back: seek(to: timeline.backTarget(from: time, skipping: skipped))
        case .togglePlay: togglePlay()
        case .alwaysSkip, .end: break
        }
    }
}

/// Workouts the watch has already ended. If watchOS ends a workout on its own, the phone keeps
/// sending snapshots with the same ID; without this they'd start a second workout.
struct EndedWorkouts {
    static let capacity = 20
    private var ids: [UUID] = []

    mutating func markEnded(_ id: UUID) {
        guard id != WorkoutSnapshot.unidentified, !ids.contains(id) else { return }
        ids.append(id)
        if ids.count > Self.capacity { ids.removeFirst(ids.count - Self.capacity) }
    }

    func allowsStart(_ id: UUID) -> Bool {
        id == WorkoutSnapshot.unidentified || !ids.contains(id)
    }

    func contains(_ id: UUID) -> Bool { id != WorkoutSnapshot.unidentified && ids.contains(id) }
}

/// The watch ended a video workout (at its end, or with End and save) but the phone's player is
/// still open (the End didn't reach it): ask again every few seconds while the phone keeps sending it.
struct EndResender {
    let interval: TimeInterval
    private var lastAsked: Date?
    /// Workouts the watch ended on purpose mid-video ("End and save", or no answer).
    private var endedHere: Set<UUID> = []

    init(interval: TimeInterval) { self.interval = interval }

    mutating func endedOnWatch(_ id: UUID) { endedHere.insert(id) }

    mutating func shouldAsk(workoutID: UUID, ended: EndedWorkouts, finished: Bool, at now: Date) -> Bool {
        guard finished || endedHere.contains(workoutID), ended.contains(workoutID) else { return false }
        if let lastAsked, now.timeIntervalSince(lastAsked) < interval { return false }
        lastAsked = now
        return true
    }
}

/// Every video's "always skip" list, sent from the phone so the watch's timer workouts skip the same
/// exercises. It rides in the application context next to whatever else is there.
struct SkipLists: Equatable {
    /// Sorted exercise numbers per video.
    let lists: [String: [Int]]

    init(_ lists: [String: [Int]]) {
        self.lists = lists.mapValues { $0.sorted() }
    }

    private static let key = "skipLists"

    var message: [String: Any] { [Self.key: lists] }

    /// `context` with these lists added (replacing any older ones).
    func merged(into context: [String: Any]) -> [String: Any] {
        context.merging(message) { _, new in new }
    }

    init?(message: [String: Any]) {
        guard let raw = message[Self.key] as? [String: [Int]] else { return nil }
        self.init(raw)
    }
}

/// A video the watch asked the phone to open, kept until the app is fully in front: a screen asked
/// for while the app is still coming forward (from a notification tap) can be dropped by SwiftUI.
struct PendingOpen {
    private(set) var videoID: String?

    mutating func received(_ id: String) { videoID = id }

    /// The video to open now, once; nil while the app isn't active yet.
    mutating func take(appIsActive: Bool) -> String? {
        guard appIsActive, let id = videoID else { return nil }
        videoID = nil
        return id
    }
}

/// One opening of the phone's workout sheet. A new id every time, so SwiftUI builds a fresh
/// sheet (which starts its player) even when it's the same video as before.
struct SheetRequest<Item>: Identifiable {
    let id = UUID()
    let item: Item
}

/// The phone's workout sheet opened for the watch, Siri or a notification. A sheet already up
/// (say, after a workout, with its summary) is closed first, and the new one opens only once
/// SwiftUI says the old one has gone: asking for both at once can leave the old one in place.
struct WorkoutSheetQueue<Item> {
    /// What the sheet shows; nil while nothing is up or the old one is closing.
    private(set) var current: SheetRequest<Item>?
    private var closing = false
    private var waiting: Item?
    /// Counts the waits for an old sheet to go, so a late fallback only ends its own wait.
    private(set) var wait = 0

    /// The sheet that's up, or else the one waiting to open.
    var upcoming: Item? { current?.item ?? waiting }

    mutating func open(_ item: Item) {
        if current == nil, !closing {
            current = SheetRequest(item: item)
        } else {
            if waiting == nil { wait += 1 }
            waiting = item
            if current != nil { current = nil; closing = true }
        }
    }

    /// The sheet was swiped or closed from inside: nothing should follow it.
    mutating func closedByUser() {
        guard current != nil else { return }       // already closing on our own
        closing = true
        current = nil
        waiting = nil
    }

    /// SwiftUI's onDismiss: the old sheet has gone, so a waiting one can open.
    mutating func dismissed() {
        closing = false
        guard current == nil, let item = waiting else { return }
        waiting = nil
        current = SheetRequest(item: item)
    }

    /// In case the old sheet never reports going: open the waiting one anyway, if `wait` is
    /// still the wait in progress.
    mutating func stopWaiting(_ wait: Int) {
        guard closing, waiting != nil, wait == self.wait else { return }
        dismissed()
    }

    var isWaiting: Bool { waiting != nil }
}
