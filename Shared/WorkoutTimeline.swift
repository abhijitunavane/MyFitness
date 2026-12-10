import Foundation

/// A video workout as stored in `Shared/Timelines/<videoID>.json`.
/// Blocks are compact (one work/rest pattern per round); `segments` expands
/// them into absolute video times, which is what the player and watch use.
struct WorkoutTimeline: Codable, Identifiable, Hashable {
    struct Block: Codable, Hashable {
        let name: String
        let work: Double
        let rest: Double
        /// Extra seconds the video rests before this block starts, on top of the usual rest.
        var breakBefore: Double? = nil
        let exercises: [String]
    }

    let videoID: String
    let title: String
    let videoLength: Double
    let firstExerciseStart: Double
    let usesDumbbells: Bool
    let blocks: [Block]
    /// Set for imported or edited workouts whose timings don't follow a regular pattern.
    /// When present it is used instead of `blocks`. Already normalised (see the init below).
    var customSegments: [Segment]? = nil
    /// Weights picked per exercise in the editor, by exercise number: 0 = None. An exercise not in
    /// here is at Plan (see `plannedKg`).
    var exerciseKg: [Int: Double]? = nil

    var id: String { videoID }

    init(videoID: String, title: String, videoLength: Double, firstExerciseStart: Double,
         usesDumbbells: Bool, blocks: [Block]) {
        self.videoID = videoID
        self.title = title
        self.videoLength = videoLength
        self.firstExerciseStart = firstExerciseStart
        self.usesDumbbells = usesDumbbells
        self.blocks = blocks
    }

    /// A workout with any timings. Exercises are sorted by start and numbered; the gaps between
    /// them become rests (rests passed in only mark those gaps), and nothing trails the
    /// last exercise. That keeps the segments back to back, which skip and back rely on.
    init(videoID: String, title: String, videoLength: Double, usesDumbbells: Bool, segments: [Segment]) {
        let works = segments.filter { $0.kind == .work && $0.duration > 0 }.sorted { $0.start < $1.start }
        var result: [Segment] = []
        for (i, w) in works.enumerated() {
            let number = i + 1
            if let prev = result.last, w.start > prev.end {
                result.append(Segment(kind: .rest, name: "Rest", block: prev.block, exerciseNumber: number - 1,
                                      start: prev.end, duration: w.start - prev.end))
            }
            // An exercise that overlaps the one before starts where that one ends.
            let start = max(w.start, result.last?.end ?? w.start)
            let duration = w.end - start
            guard duration > 0 else { continue }
            result.append(Segment(kind: .work, name: w.name, block: w.block, exerciseNumber: number,
                                  start: start, duration: duration))
        }
        // Renumber in case an overlapped exercise was dropped.
        var n = 0
        result = result.map { s in
            if s.kind == .work { n += 1 }
            return Segment(kind: s.kind, name: s.name, block: s.block, exerciseNumber: n, start: s.start, duration: s.duration)
        }
        self.init(videoID: videoID, title: title, videoLength: videoLength,
                  firstExerciseStart: result.first?.start ?? 0, usesDumbbells: usesDumbbells, blocks: [])
        self.customSegments = result
    }

    /// Every exercise and rest period, in video time.
    /// A rest follows every exercise except the very last one; the rest before a block
    /// also includes that block's `breakBefore`.
    var segments: [Segment] {
        if let customSegments { return customSegments }
        var result: [Segment] = []
        var t = firstExerciseStart
        let total = exerciseCount
        var index = 0
        for (b, block) in blocks.enumerated() {
            for (e, name) in block.exercises.enumerated() {
                index += 1
                result.append(Segment(kind: .work, name: name, block: block.name,
                                      exerciseNumber: index, start: t, duration: block.work))
                t += block.work
                if index < total {
                    let endsBlock = e == block.exercises.count - 1 && b + 1 < blocks.count
                    let rest = block.rest + (endsBlock ? blocks[b + 1].breakBefore ?? 0 : 0)
                    result.append(Segment(kind: .rest, name: "Rest", block: block.name,
                                          exerciseNumber: index, start: t, duration: rest))
                    t += rest
                }
            }
        }
        return result
    }

    var exerciseCount: Int {
        if let customSegments { return customSegments.filter { $0.kind == .work }.count }
        return blocks.reduce(0) { $0 + $1.exercises.count }
    }
}

struct Segment: Codable, Hashable {
    enum Kind: String, Codable { case work, rest }
    let kind: Kind
    let name: String
    let block: String
    /// 1-based number of the exercise this belongs to (a rest shares the number of the exercise before it).
    let exerciseNumber: Int
    let start: Double
    let duration: Double
    var end: Double { start + duration }
}

/// What to show at a given video time.
struct TimelinePosition: Hashable {
    enum Phase: Hashable { case intro, segment, finished }
    let phase: Phase
    let segment: Segment?
    let next: Segment?          // next exercise (never a rest)
    let remaining: Double       // seconds left in this segment (or until the first exercise)
    let progress: Double        // 0...1 through this segment
    let exerciseCount: Int
}

extension WorkoutTimeline {
    /// What to show at `time`. "Next" never names an exercise in `skipped` (exercise numbers).
    func position(at time: Double, skipping skipped: Set<Int> = []) -> TimelinePosition {
        let segs = segments
        let count = exerciseCount
        guard let first = segs.first else {
            return TimelinePosition(phase: .finished, segment: nil, next: nil, remaining: 0, progress: 1, exerciseCount: 0)
        }
        if time < first.start {
            let next = segs.first { $0.kind == .work && !skipped.contains($0.exerciseNumber) }
            return TimelinePosition(phase: .intro, segment: nil, next: next,
                                    remaining: first.start - time, progress: time / first.start, exerciseCount: count)
        }
        guard let i = segs.firstIndex(where: { time < $0.end }) else {
            return TimelinePosition(phase: .finished, segment: segs.last, next: nil, remaining: 0, progress: 1, exerciseCount: count)
        }
        let seg = segs[i]
        let next = segs[(i + 1)...].first { $0.kind == .work && !skipped.contains($0.exerciseNumber) }
        return TimelinePosition(phase: .segment, segment: seg, next: next,
                                remaining: seg.end - time,
                                progress: (time - seg.start) / seg.duration,
                                exerciseCount: count)
    }

    /// Where Skip goes: the start of the rest before the next exercise (jumping over any always-skipped
    /// exercise), so there's a breather and a "Rest, next …" first. During that rest, or when the next
    /// exercise follows straight on, the start of that exercise. Nil on the last one.
    func skipTarget(from time: Double, skipping skipped: Set<Int> = []) -> Double? {
        let segs = segments
        guard let i = segs.firstIndex(where: { $0.kind == .work && $0.start > time + 0.5 && !skipped.contains($0.exerciseNumber) })
        else { return nil }
        // Segments are back to back, so the rest before an exercise is the segment just before it.
        if i > 0, segs[i - 1].kind == .rest, segs[i - 1].start > time + 0.5 { return segs[i - 1].start }
        return segs[i].start
    }

    /// Inside an always-skipped exercise: where to jump (the next exercise not skipped, or the end of
    /// the workout). Nil anywhere else, so rests and the intro play as normal.
    func autoSkipTarget(at time: Double, skipping skipped: Set<Int>) -> Double? {
        guard !skipped.isEmpty,
              let current = segments.first(where: { $0.kind == .work && $0.start <= time && time < $0.end }),
              skipped.contains(current.exerciseNumber) else { return nil }
        let next = segments.first { $0.kind == .work && $0.start > current.start && !skipped.contains($0.exerciseNumber) }
        return next?.start ?? segments.last?.end
    }

    /// Which exercise "Always skip" means right now: the one being done, or during a rest or the
    /// intro the one coming up. Nil once the workout is over.
    func exerciseToMark(at time: Double) -> Int? {
        let pos = position(at: time)
        switch pos.phase {
        case .finished: return nil
        case .intro: return pos.next?.exerciseNumber
        case .segment: return pos.segment?.kind == .work ? pos.segment?.exerciseNumber : pos.next?.exerciseNumber
        }
    }

    /// Where Back goes: restart the current (or just-finished) exercise,
    /// or the previous exercise if we're within 3 s of the start. Before the first exercise: video start.
    func backTarget(from time: Double, skipping skipped: Set<Int> = []) -> Double {
        let works = segments.filter { $0.kind == .work && !skipped.contains($0.exerciseNumber) }
        guard let i = works.lastIndex(where: { $0.start <= time }) else { return 0 }
        if time - works[i].start > 3 || i == 0 { return works[i].start }
        return works[i - 1].start
    }

    /// Loads a timeline bundled with the app.
    static func bundled(_ videoID: String, bundle: Bundle = .main) -> WorkoutTimeline? {
        guard let url = bundle.url(forResource: videoID, withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(WorkoutTimeline.self, from: data)
    }

    static let bundledIDs = ["cbKkB3POqaY", "WxAkMuXERBE", "l9_SoClAO5g"]

    /// A workout by video: the saved (imported or edited) one, else the bundled one, so
    /// history and the routine still have a name for a built-in that was deleted.
    static func find(_ videoID: String, bundle: Bundle = .main) -> WorkoutTimeline? {
        WorkoutStore.shared.timeline(videoID) ?? bundled(videoID, bundle: bundle)
    }

    /// A YouTube video ID is exactly 11 characters of A–Z, a–z, 0–9, `-` and `_`.
    /// Checked before an ID goes into the player's HTML.
    static func isValidVideoID(_ id: String) -> Bool {
        id.count == 11 && id.unicodeScalars.allSatisfy {
            ("A"..."Z").contains($0) || ("a"..."z").contains($0) || ("0"..."9").contains($0) || $0 == "-" || $0 == "_"
        }
    }
}

extension Double {
    /// 34 -> "0:34", 2073 -> "34:33"
    var clockString: String {
        let s = Int(self.rounded(.up))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

extension Double {
    /// "1:05" -> 65, "1:02:03" -> 3723, "45" -> 45. Nil for anything else.
    init?(clock text: String) {
        let parts = text.trimmingCharacters(in: .whitespaces).split(separator: ":", omittingEmptySubsequences: false)
        guard (1...3).contains(parts.count) else { return nil }
        var total = 0
        for (i, part) in parts.enumerated() {
            guard !part.isEmpty, part.allSatisfy(\.isASCII), part.allSatisfy(\.isNumber), let n = Int(part) else { return nil }
            if i > 0, n >= 60 { return nil }
            total = total * 60 + n
        }
        self = Double(total)
    }
}
