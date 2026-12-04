import Combine
import Foundation

/// Exercises marked "always skip", per video, kept on the phone across launches.
/// Restored from the Library.
final class SkipStore: ObservableObject {
    static let shared = SkipStore(defaults: .standard)

    private let defaults: UserDefaults
    @Published private var cache: [String: Set<Int>] = [:]

    init(defaults: UserDefaults) { self.defaults = defaults }

    func skipped(_ videoID: String) -> Set<Int> {
        if let cached = cache[videoID] { return cached }
        let stored = Set(defaults.array(forKey: Self.key(videoID)) as? [Int] ?? [])
        cache[videoID] = stored
        return stored
    }

    func add(_ exercise: Int, videoID: String) { update(videoID) { $0.insert(exercise) } }
    func restore(_ exercise: Int, videoID: String) { update(videoID) { $0.remove(exercise) } }

    private func update(_ videoID: String, _ change: (inout Set<Int>) -> Void) {
        var set = skipped(videoID)
        change(&set)
        cache[videoID] = set
        defaults.set(set.sorted(), forKey: Self.key(videoID))
    }

    private static func key(_ videoID: String) -> String { "alwaysSkip.\(videoID)" }
}
