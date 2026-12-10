import Foundation

/// One exercise being edited before a workout is saved.
struct DraftItem: Identifiable, Hashable {
    var id = UUID()
    var name: String
    var start: Double
    var duration: Double
    var block: String
    /// The dumbbells for this exercise: nil = Plan, 0 = None.
    var kg: Double?

    init(name: String, start: Double, duration: Double, block: String = "Workout", kg: Double? = nil) {
        self.name = name
        self.start = start
        self.duration = duration
        self.block = block
        self.kg = kg
    }

    var end: Double { start + duration }
}

/// A workout being imported or edited. Only exercises are listed; the rests are the gaps.
struct TimelineDraft: Hashable {
    enum Problem: Hashable {
        case noExercises
        case unnamed(Int)       // 1-based, in time order
        case tooShort(Int)
        case pastTheEnd(Int)
        case overlaps(Int)      // starts before the exercise before it ends

        var message: String {
            switch self {
            case .noExercises: "Add at least one exercise."
            case .unnamed(let n): "Exercise \(n) needs a name."
            case .tooShort(let n): "Exercise \(n) needs a length."
            case .pastTheEnd(let n): "Exercise \(n) runs past the end of the video."
            case .overlaps(let n): "Exercise \(n) starts before the one before it ends."
            }
        }
    }

    var videoID: String
    var title: String
    var videoLength: Double
    var usesDumbbells: Bool
    var items: [DraftItem]

    init(videoID: String, title: String, videoLength: Double, usesDumbbells: Bool, items: [DraftItem]) {
        self.videoID = videoID
        self.title = title
        self.videoLength = videoLength
        self.usesDumbbells = usesDumbbells
        self.items = items
    }

    /// For editing a saved workout.
    init(_ timeline: WorkoutTimeline) {
        self.init(videoID: timeline.videoID, title: timeline.title, videoLength: timeline.videoLength,
                  usesDumbbells: timeline.usesDumbbells,
                  items: timeline.segments.filter { $0.kind == .work }.map {
                      DraftItem(name: $0.name, start: $0.start, duration: $0.duration, block: $0.block,
                                kg: timeline.exerciseKg?[$0.exerciseNumber])
                  })
    }

    var sortedItems: [DraftItem] { items.sorted { $0.start < $1.start } }

    var problems: [Problem] {
        let sorted = sortedItems
        guard !sorted.isEmpty else { return [.noExercises] }
        var result: [Problem] = []
        for (i, item) in sorted.enumerated() {
            let n = i + 1
            if item.name.trimmingCharacters(in: .whitespaces).isEmpty { result.append(.unnamed(n)) }
            if item.duration <= 0 { result.append(.tooShort(n)) }
            if videoLength > 0, item.end > videoLength + 0.5 { result.append(.pastTheEnd(n)) }
            if i > 0, item.start < sorted[i - 1].end - 0.01 { result.append(.overlaps(n)) }
        }
        return result
    }

    /// The workout to save, or nil while there are problems.
    var timeline: WorkoutTimeline? {
        guard problems.isEmpty else { return nil }
        let name = title.trimmingCharacters(in: .whitespaces)
        let sorted = sortedItems
        var t = WorkoutTimeline(
            videoID: videoID, title: name.isEmpty ? "Video workout" : name, videoLength: videoLength,
            usesDumbbells: usesDumbbells,
            segments: sorted.map {
                Segment(kind: .work, name: $0.name.trimmingCharacters(in: .whitespaces), block: $0.block,
                        exerciseNumber: 0, start: $0.start, duration: $0.duration)
            })
        // Exercises are numbered in time order, as sorted here (none overlap: that's a problem above).
        var weights: [Int: Double] = [:]
        for (i, item) in sorted.enumerated() { if let kg = item.kg { weights[i + 1] = kg } }
        t.exerciseKg = weights.isEmpty ? nil : weights
        return t
    }

    /// "Same for all…": every exercise at `kg` (nil = Plan), except those set to None.
    static func settingAll(_ items: [DraftItem], to kg: Double?) -> [DraftItem] {
        // None stays None, and stretches stay without dumbbells.
        items.map { var i = $0; if i.kg != 0, i.block != "Cool-down" { i.kg = kg }; return i }
    }

    /// Lays out `count` exercises of `work` seconds with `rest` between, from `firstStart`.
    /// Names already typed are kept, in order; nothing goes past the end of the video.
    mutating func fillPattern(firstStart: Double, work: Double, rest: Double, count: Int) {
        let old = sortedItems
        var result: [DraftItem] = []
        for i in 0..<max(count, 0) {
            let start = firstStart + Double(i) * (work + rest)
            if videoLength > 0, start + work > videoLength { break }
            result.append(DraftItem(name: i < old.count ? old[i].name : "Exercise \(i + 1)",
                                    start: start, duration: work,
                                    block: i < old.count ? old[i].block : "Workout",
                                    kg: i < old.count ? old[i].kg : nil))
        }
        items = result
    }
}

/// A part of a workout with one rhythm: each exercise lasts `work` seconds with `rest` seconds
/// between. Gemini reads these; `layout` works out every start, so one misread second can't put
/// the whole plan out.
struct PlanBlock: Equatable {
    var name: String
    /// When the block's first exercise starts, in seconds into the video.
    var start: Double?
    /// The break before the first exercise, used when `start` is missing or impossible.
    var breakBefore: Double?
    var work: Double
    var rest: Double
    var exercises: [String]

    /// The exercises, block after block. A block starts at its own start unless that would overlap
    /// the block before; then it follows that block after its break (or, if none is given, after
    /// the usual rest). Blocks with no length and exercises with no name are left out.
    static func layout(_ blocks: [PlanBlock]) -> [DraftItem] {
        var items: [DraftItem] = []
        var end: Double?            // where the last exercise so far ends
        var lastRest: Double = 0
        for block in blocks {
            guard block.work.isFinite, block.work > 0 else { continue }
            let rest = block.rest.isFinite ? max(block.rest, 0) : 0
            let names = block.exercises.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            guard !names.isEmpty else { continue }
            let breakBefore = block.breakBefore.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
            var time: Double
            if let start = block.start, start.isFinite, start >= (end ?? 0) {
                time = start
            } else {
                time = (end ?? 0) + (breakBefore ?? (end == nil ? 0 : lastRest))
            }
            let label = block.name.trimmingCharacters(in: .whitespacesAndNewlines)
            for name in names {
                items.append(DraftItem(name: name, start: time, duration: block.work, block: label.isEmpty ? "Workout" : label))
                end = time + block.work
                time += block.work + rest
            }
            lastRest = rest
        }
        return items
    }
}

/// Tap-along: while the video plays, the user taps Exercise when one starts and Rest when it
/// stops. Each exercise runs from its tap to the next tap.
struct TapAlongRecorder {
    enum Kind { case work, rest }
    private struct Tap {
        let kind: Kind
        let time: Double
        let name: String?
    }
    private var taps: [Tap] = []

    var isEmpty: Bool { taps.isEmpty }
    /// True while an exercise is open (the last useful tap was Exercise).
    var inExercise: Bool { taps.last?.kind == .work }

    /// A tap earlier than ones already made (the video was scrubbed back) re-records from there.
    mutating func tap(_ kind: Kind, at time: Double, name: String? = nil) {
        taps.removeAll { $0.time >= time }
        taps.append(Tap(kind: kind, time: time, name: name?.isEmpty == true ? nil : name))
    }

    mutating func undo() { if !taps.isEmpty { taps.removeLast() } }

    func items(endingAt end: Double) -> [DraftItem] {
        var result: [DraftItem] = []
        var open: Tap?
        func close(at time: Double) {
            guard let o = open, time > o.time else { return }
            result.append(DraftItem(name: o.name ?? "Exercise \(result.count + 1)", start: o.time, duration: time - o.time))
            open = nil
        }
        for tap in taps {
            close(at: tap.time)
            if tap.kind == .work { open = tap }
        }
        close(at: end)
        return result
    }
}
