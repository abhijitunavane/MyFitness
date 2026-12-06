import Foundation

/// Finds the YouTube video ID in whatever the user pasted: a watch, youtu.be, shorts, embed or
/// live link (with any extra parameters), or a bare 11-character ID.
enum VideoLink {
    static func id(from text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if WorkoutTimeline.isValidVideoID(trimmed) { return trimmed }
        let withScheme = trimmed.contains("://") ? trimmed : "https://" + trimmed
        guard let url = URLComponents(string: withScheme), let host = url.host?.lowercased() else { return nil }
        let candidate: String?
        if host == "youtu.be" || host == "www.youtu.be" {
            candidate = url.path.split(separator: "/").first.map(String.init)
        } else if host == "youtube.com" || host.hasSuffix(".youtube.com") || host == "youtube-nocookie.com"
                    || host.hasSuffix(".youtube-nocookie.com") {
            let parts = url.path.split(separator: "/").map(String.init)
            if parts.first == "watch" {
                candidate = url.queryItems?.first { $0.name == "v" }?.value
            } else if parts.count >= 2, ["shorts", "embed", "live", "v"].contains(parts[0]) {
                candidate = parts[1]
            } else {
                candidate = nil
            }
        } else {
            candidate = nil
        }
        guard let candidate, WorkoutTimeline.isValidVideoID(candidate) else { return nil }
        return candidate
    }

    static func watchURL(_ id: String) -> URL { URL(string: "https://www.youtube.com/watch?v=\(id)")! }
}
