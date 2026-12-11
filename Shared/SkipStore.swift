import Combine
import Foundation

/// Exercises marked "always skip", per video, kept on the phone across launches.
/// Restored from the Library.
final class SkipStore: ObservableObject {
    static let shared = SkipStore(defaults: .standard)

    private let defaults: UserDefaults
    @Published private var cache: [String: Set<Int>] = [:]
    /// Called after any list changes (the phone sends the lists to the watch).
    var onChange: (() -> Void)?

    init(defaults: UserDefaults) { self.defaults = defaults }

    func skipped(_ videoID: String) -> Set<Int> {
        if let cached = cache[videoID] { return cached }
        let stored = Set(defaults.array(forKey: Self.key(videoID)) as? [Int] ?? [])
        cache[videoID] = stored
        return stored
    }

    /// The same list without remembering it: safe to call while SwiftUI draws a view.
    func peek(_ videoID: String) -> Set<Int> {
        cache[videoID] ?? Set(defaults.array(forKey: Self.key(videoID)) as? [Int] ?? [])
    }

    func add(_ exercise: Int, videoID: String) { update(videoID) { $0.insert(exercise) } }
    func restore(_ exercise: Int, videoID: String) { update(videoID) { $0.remove(exercise) } }
    func clear(_ videoID: String) { update(videoID) { $0.removeAll() } }

    /// Every video with at least one skipped exercise.
    var all: SkipLists {
        let ids = defaults.dictionaryRepresentation().keys.compactMap { key -> String? in
            key.hasPrefix(Self.prefix) ? String(key.dropFirst(Self.prefix.count)) : nil
        }
        var lists: [String: [Int]] = [:]
        for id in ids {
            let set = skipped(id)
            if !set.isEmpty { lists[id] = set.sorted() }
        }
        return SkipLists(lists)
    }

    /// The watch's copy: replaced by whatever the phone last sent.
    func replaceAll(with lists: SkipLists) {
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix(Self.prefix) {
            defaults.removeObject(forKey: key)
        }
        cache = [:]
        for (id, numbers) in lists.lists {
            cache[id] = Set(numbers)
            defaults.set(numbers, forKey: Self.key(id))
        }
        onChange?()
    }

    private func update(_ videoID: String, _ change: (inout Set<Int>) -> Void) {
        var set = skipped(videoID)
        change(&set)
        cache[videoID] = set
        defaults.set(set.sorted(), forKey: Self.key(videoID))
        onChange?()
    }

    private static let prefix = "alwaysSkip."
    private static func key(_ videoID: String) -> String { prefix + videoID }
}
