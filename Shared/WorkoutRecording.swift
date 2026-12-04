import Foundation

/// Live numbers from the watch's workout session, shown on the phone's stat tiles.
struct LiveMetrics: Codable, Equatable {
    /// Beats per minute; nil until the first reading arrives.
    let heartRate: Double?
    /// Active kilocalories so far, as HealthKit counts them.
    let activeEnergy: Double
    let sentAt: Date

    private static let key = "metrics"

    var message: [String: Any] {
        [Self.key: (try? JSONEncoder().encode(self)) ?? Data()]
    }

    init(heartRate: Double?, activeEnergy: Double, sentAt: Date) {
        self.heartRate = heartRate
        self.activeEnergy = activeEnergy
        self.sentAt = sentAt
    }

    init?(message: [String: Any]) {
        guard let data = message[Self.key] as? Data,
              let m = try? JSONDecoder().decode(LiveMetrics.self, from: data) else { return nil }
        self = m
    }

    /// What the phone shows: whole bpm and whole kcal.
    var heartRateText: String { heartRate.map { "\(Int($0.rounded()))" } ?? "--" }
    var activeEnergyText: String { "\(Int(activeEnergy))" }
}

/// The watch sends metrics only when the phone would show something different.
enum MetricsThrottle {
    static func shouldSend(_ new: LiveMetrics, lastSent: LiveMetrics?) -> Bool {
        guard let last = lastSent else { return true }
        return new.heartRateText != last.heartRateText || new.activeEnergyText != last.activeEnergyText
    }
}

/// One exercise as it was actually done, in wall-clock time, for a Health workout segment.
struct RecordedSegment: Equatable {
    let name: String
    let exerciseNumber: Int
    let start: Date
    let end: Date
}

/// Turns "what the workout is showing now", fed in regularly, into the exercises actually done.
/// Rests and the intro aren't recorded; a skip or pause ends the current exercise; very short
/// stretches (tapping Skip through several exercises) are dropped.
struct SegmentRecorder {
    static let minimumDuration: TimeInterval = 3

    private(set) var completed: [RecordedSegment] = []
    private var handedOut = 0
    private var open: (segment: Segment, start: Date)?

    mutating func update(segment: Segment?, isPlaying: Bool, at date: Date) {
        let current = isPlaying && segment?.kind == .work ? segment : nil
        if let o = open, current?.start != o.segment.start { close(at: date) }
        if let current, open == nil { open = (current, date) }
    }

    mutating func finish(at date: Date) { close(at: date) }

    /// Segments completed since the last call, to add to the workout as they happen.
    mutating func takeNew() -> [RecordedSegment] {
        defer { handedOut = completed.count }
        return Array(completed[handedOut...])
    }

    private mutating func close(at date: Date) {
        guard let o = open else { return }
        open = nil
        guard date.timeIntervalSince(o.start) >= Self.minimumDuration else { return }
        completed.append(RecordedSegment(name: o.segment.name, exerciseNumber: o.segment.exerciseNumber,
                                         start: o.start, end: date))
    }
}
