import Foundation

/// What the phone tells the watch: enough for the watch to know where the workout is,
/// and to keep counting smoothly between messages.
struct WorkoutSnapshot: Codable, Equatable {
    let videoID: String
    let time: Double
    let isPlaying: Bool
    let sentAt: Date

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

    init(videoID: String, time: Double, isPlaying: Bool, sentAt: Date) {
        self.videoID = videoID
        self.time = time
        self.isPlaying = isPlaying
        self.sentAt = sentAt
    }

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
        if new.videoID != last.videoID || new.isPlaying != last.isPlaying { return true }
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

    private static let key = "command"
    var message: [String: Any] { [Self.key: rawValue] }

    init?(message: [String: Any]) {
        guard let raw = message[Self.key] as? String, let c = WatchCommand(rawValue: raw) else { return nil }
        self = c
    }
}

extension PlaybackClock {
    /// Applies a command from the watch using the same Skip/Back rules as the phone's buttons.
    func apply(_ command: WatchCommand, timeline: WorkoutTimeline) {
        switch command {
        case .skip: if let t = timeline.skipTarget(from: time) { seek(to: t) }
        case .back: seek(to: timeline.backTarget(from: time))
        case .togglePlay: togglePlay()
        }
    }
}
