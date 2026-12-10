import Foundation

/// A coaching cue: a tap and a spoken word on the watch.
enum Cue: Hashable {
    /// 3, 2, 1 before an exercise starts or ends.
    case countdown(Int)
    /// An exercise starts.
    case go(String, last: Bool)
    /// A rest starts; names the next exercise, and its dumbbells when they change.
    case rest(next: String?, kg: Double? = nil)
    /// The last exercise ended.
    case finished

    var spoken: String {
        switch self {
        case .countdown(let n): return "\(n)"
        case .go(let name, let last): return last ? "Last one. \(name)" : name
        case .rest(let next, let kg):
            guard let next else { return "Rest" }
            guard let kg else { return "Rest. Next, \(next)" }
            return "Rest. Next, \(next), \(DumbbellWeight.number(kg)) \(kg == 1 ? "kilo" : "kilos")"
        case .finished: return "Workout complete. Well done"
        }
    }

    /// Whether this cue cuts off whatever is still being said. Only the start of an exercise and the
    /// first number of a countdown do, so a long "Rest. Next, …" never delays them; "2" and "1"
    /// never cut off the number before them.
    var interrupts: Bool {
        switch self {
        case .go, .countdown(3): return true
        default: return false
        }
    }
}

/// Which cues fire as playback moves from one time to the next. Called on every clock tick;
/// a seek, skip or Back (a jump back, or forward by more than `maxStep`) fires nothing, except
/// naming the exercise it landed at the start of (or, landing at the start of a rest, what's
/// next), so jumping never sets off a burst of cues.
enum CueSchedule {
    /// `weights`: each exercise's dumbbells by number (none: not in it). A rest says the next
    /// exercise's weight when it isn't the one just done.
    static func cues(_ timeline: WorkoutTimeline, from previous: Double, to current: Double,
                     skipping skipped: Set<Int> = [], weights: [Int: Double] = [:], maxStep: Double = 1.5) -> [Cue] {
        let segs = timeline.segments
        guard current != previous, !segs.isEmpty else { return [] }
        let works = segs.filter { $0.kind == .work && !skipped.contains($0.exerciseNumber) }
        let lastWork = works.last?.exerciseNumber

        func go(_ s: Segment) -> Cue { .go(s.name, last: s.exerciseNumber == lastWork) }
        func nextWork(after s: Segment) -> Segment? { works.first { $0.start >= s.end } }
        /// After exercise `done`: names `next`, with its weight if that's a change.
        func restCue(after done: Int, next: Segment?) -> Cue {
            let kg = next.flatMap { weights[$0.exerciseNumber] }
            return .rest(next: next?.name, kg: kg == weights[done] ? nil : kg)
        }

        if current < previous || current - previous > maxStep {
            if let landed = works.first(where: { $0.start <= current && current < $0.start + 1 }) { return [go(landed)] }
            if let rest = segs.first(where: { $0.kind == .rest && $0.start <= current && current < $0.start + 1 }) {
                return [restCue(after: rest.exerciseNumber, next: nextWork(after: rest))]
            }
            return []
        }

        // Every moment something happens, in time order. A countdown runs into an exercise that
        // will be done, and into the end of one (not into a rest that leads to a skipped one).
        var events: [(time: Double, cue: Cue)] = []
        func countdown(to t: Double) { for n in 1...3 { events.append((t - Double(n), .countdown(n))) } }
        for s in segs {
            let skippedWork = s.kind == .work && skipped.contains(s.exerciseNumber)
            if skippedWork { continue }
            switch s.kind {
            case .work:
                countdown(to: s.start)
                events.append((s.start, go(s)))
                countdown(to: s.end)
                if s.exerciseNumber == lastWork {
                    events.append((s.end, .finished))
                } else if nextWork(after: s)?.start != s.end {
                    events.append((s.end, restCue(after: s.exerciseNumber, next: nextWork(after: s))))
                }
            case .rest:
                break   // announced at the end of the exercise before it
            }
        }
        // The same countdown can be listed twice (an exercise ending where the next begins).
        var seen = Set<Double>()
        return events
            .filter { previous < $0.time && $0.time <= current }
            .sorted { $0.time < $1.time }
            .filter { e in
                if case .countdown = e.cue { return seen.insert(e.time).inserted }
                return true
            }
            .map(\.cue)
    }
}

/// Feeds `CueSchedule` the clock's times as they come. A step back of under 2 s is clock noise
/// (the watch's estimate being corrected by a new snapshot), not a seek: it's ignored, so the
/// same cue doesn't fire twice. Nothing fires while paused.
struct CueTracker {
    var maxStep: Double = 1.5
    private(set) var last: Double?

    init(maxStep: Double = 1.5) { self.maxStep = maxStep }

    mutating func update(_ timeline: WorkoutTimeline, time: Double, isPlaying: Bool,
                         skipping: Set<Int> = [], weights: [Int: Double] = [:]) -> [Cue] {
        guard let previous = last else { last = time; return [] }
        if time < previous, previous - time < 2 { return [] }
        last = time
        guard isPlaying else { return [] }
        return CueSchedule.cues(timeline, from: previous, to: time, skipping: skipping, weights: weights, maxStep: maxStep)
    }
}

/// The coaching-cue switches, set in the phone's Settings and sent to the watch, which plays both.
final class CueSettings: ObservableObject {
    static let shared = CueSettings()

    @Published var haptics: Bool {
        didSet {
            defaults.set(haptics, forKey: Self.hapticsKey)
            if haptics != oldValue { onChange?() }
        }
    }
    @Published var speech: Bool {
        didSet {
            defaults.set(speech, forKey: Self.speechKey)
            if speech != oldValue { onChange?() }
        }
    }

    /// Other audio (Spotify, Apple Music) dips while a cue is spoken; off: the cue plays over it.
    @Published var duckMusic: Bool {
        didSet {
            defaults.set(duckMusic, forKey: Self.duckKey)
            if duckMusic != oldValue { onChange?() }
        }
    }

    /// Called when a switch changes (the phone sends them to the watch).
    var onChange: (() -> Void)?
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        haptics = defaults.object(forKey: Self.hapticsKey) as? Bool ?? true
        speech = defaults.object(forKey: Self.speechKey) as? Bool ?? true
        duckMusic = defaults.object(forKey: Self.duckKey) as? Bool ?? true
    }

    /// Both switches added to a message for the watch.
    func merged(into message: [String: Any]) -> [String: Any] {
        message.merging([Self.messageKey: haptics, Self.speechMessageKey: speech, Self.duckMessageKey: duckMusic]) { _, new in new }
    }

    /// Takes the switches from the phone's message, if it has them.
    func apply(message: [String: Any]) {
        if let on = message[Self.messageKey] as? Bool, on != haptics { haptics = on }
        if let on = message[Self.speechMessageKey] as? Bool, on != speech { speech = on }
        if let on = message[Self.duckMessageKey] as? Bool, on != duckMusic { duckMusic = on }
    }

    private static let messageKey = "cueHaptics"
    private static let speechMessageKey = "cueSpeech"
    private static let hapticsKey = "cues.haptics"
    private static let speechKey = "cues.speech"
    private static let duckMessageKey = "cueDuck"
    private static let duckKey = "cues.duckMusic"
}
