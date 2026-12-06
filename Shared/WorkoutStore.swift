import Combine
import Foundation

/// Every video workout the app knows: the built-in ones (bundled JSON) plus imported ones.
/// Built-ins can be edited (the edit is kept) or deleted (hidden), and "restore" brings them back
/// as shipped. Saved as one JSON file. On the watch it's a copy of the phone's list.
final class WorkoutStore: ObservableObject {
    static let shared = WorkoutStore(
        directory: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Workouts", isDirectory: true),
        skips: .shared)

    private struct Saved: Codable {
        var custom: [WorkoutTimeline] = []      // imported workouts and edited built-ins, in the order added
        var hidden: [String] = []               // deleted built-ins
    }

    @Published private(set) var all: [WorkoutTimeline] = []
    /// Called after any change (the phone sends the list to the watch).
    var onChange: (() -> Void)?

    private let file: URL
    private let bundle: Bundle
    private let skips: SkipStore?
    private var saved: Saved

    /// `skips`: the always-skip lists to clear when a workout's exercises change or it goes away.
    /// (The watch never edits workouts, and its lists are replaced by the phone's anyway.)
    init(directory: URL, bundle: Bundle = .main, skips: SkipStore? = nil) {
        self.skips = skips
        self.file = directory.appendingPathComponent("workouts.json")
        self.bundle = bundle
        if let data = try? Data(contentsOf: file), let s = try? JSONDecoder().decode(Saved.self, from: data) {
            saved = s
        } else {
            saved = Saved()
        }
        all = Self.list(saved, bundle: bundle)
    }

    func timeline(_ videoID: String) -> WorkoutTimeline? { all.first { $0.videoID == videoID } }

    func isBuiltIn(_ videoID: String) -> Bool { WorkoutTimeline.bundledIDs.contains(videoID) }

    /// True when "Restore built-in workouts" would change something.
    var hasHiddenOrEditedBuiltIns: Bool {
        !saved.hidden.isEmpty || saved.custom.contains { isBuiltIn($0.videoID) }
    }

    /// Adds a workout, or replaces the one with the same video.
    func save(_ timeline: WorkoutTimeline) {
        change {
            if let i = $0.custom.firstIndex(where: { $0.videoID == timeline.videoID }) {
                $0.custom[i] = timeline
            } else {
                $0.custom.append(timeline)
            }
            $0.hidden.removeAll { $0 == timeline.videoID }
        }
    }

    /// Saves an edit. "Always skip" remembers exercises by number, so if the exercises changed
    /// the video's list no longer fits and is cleared.
    func save(_ timeline: WorkoutTimeline, replacing old: WorkoutTimeline?) {
        save(timeline)
        if old.map({ Self.exerciseNames($0) != Self.exerciseNames(timeline) }) ?? true {
            skips?.clear(timeline.videoID)
        }
    }

    func delete(_ videoID: String) {
        skips?.clear(videoID)
        change {
            $0.custom.removeAll { $0.videoID == videoID }
            if isBuiltIn(videoID), !$0.hidden.contains(videoID) { $0.hidden.append(videoID) }
        }
    }

    /// Brings back deleted built-ins and undoes edits to them. Imported workouts stay.
    func restoreBuiltIns() {
        for edited in saved.custom where isBuiltIn(edited.videoID) {
            let shipped = WorkoutTimeline.bundled(edited.videoID, bundle: bundle)
            if shipped.map({ Self.exerciseNames($0) != Self.exerciseNames(edited) }) ?? true {
                skips?.clear(edited.videoID)
            }
        }
        change {
            $0.hidden = []
            $0.custom.removeAll { isBuiltIn($0.videoID) }
        }
    }

    /// The watch's copy: exactly the phone's list.
    func replaceAll(with timelines: [WorkoutTimeline]) {
        change {
            $0.custom = timelines
            $0.hidden = WorkoutTimeline.bundledIDs.filter { id in !timelines.contains { $0.videoID == id } }
        }
    }

    private static func exerciseNames(_ t: WorkoutTimeline) -> [String] {
        t.segments.filter { $0.kind == .work }.map(\.name)
    }

    private func change(_ edit: (inout Saved) -> Void) {
        edit(&saved)
        all = Self.list(saved, bundle: bundle)
        persist()
        onChange?()
    }

    private func persist() {
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(saved).write(to: file, options: .atomic)
        } catch {
            print("WorkoutStore: couldn't save: \(error)")
        }
    }

    /// Built-ins first (an edit stays in the built-in's place), then imported workouts.
    private static func list(_ saved: Saved, bundle: Bundle) -> [WorkoutTimeline] {
        let builtIns = WorkoutTimeline.bundledIDs.compactMap { id -> WorkoutTimeline? in
            if saved.hidden.contains(id) { return nil }
            return saved.custom.first { $0.videoID == id } ?? WorkoutTimeline.bundled(id, bundle: bundle)
        }
        let imported = saved.custom.filter { !WorkoutTimeline.bundledIDs.contains($0.videoID) }
        return builtIns + imported
    }
}

/// Every workout timeline, sent from the phone to the watch with `transferUserInfo` whenever the
/// Library changes (not in the application context, which goes out with every snapshot and
/// has a size limit).
struct TimelineSet: Equatable {
    let timelines: [WorkoutTimeline]

    init(_ timelines: [WorkoutTimeline]) { self.timelines = timelines }

    private static let key = "timelines"

    var message: [String: Any] {
        [Self.key: (try? JSONEncoder().encode(timelines)) ?? Data()]
    }

    /// `context` with this list added (replacing any older one).
    func merged(into context: [String: Any]) -> [String: Any] {
        context.merging(message) { _, new in new }
    }

    static func isTimelineSet(_ message: [String: Any]) -> Bool { message[key] is Data }

    init?(message: [String: Any]) {
        guard let data = message[Self.key] as? Data,
              let list = try? JSONDecoder().decode([WorkoutTimeline].self, from: data) else { return nil }
        self.init(list)
    }
}
