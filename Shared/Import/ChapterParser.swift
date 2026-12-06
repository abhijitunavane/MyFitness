import Foundation

/// Reads the chapter list many workout videos put in their description ("0:15 Squats").
enum ChapterParser {
    struct Chapter: Hashable {
        let start: Double
        let title: String
    }

    /// Lines that start with a time, in order. Fewer than two, or times going backwards, means
    /// the description has no chapter list, so nothing is returned.
    static func chapters(in description: String) -> [Chapter] {
        let pattern = #"^\s*[\(\[]?((?:\d{1,2}:)?\d{1,2}:\d{2})[\)\]]?\s*(?:[-–—|:.]\s*)?(.+?)\s*$"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        var result: [Chapter] = []
        for line in description.components(separatedBy: .newlines) {
            let ns = line as NSString
            guard let m = regex.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) else { continue }
            let time = ns.substring(with: m.range(at: 1))
            let title = ns.substring(with: m.range(at: 2))
            guard let seconds = seconds(time) else { continue }
            if let last = result.last, seconds <= last.start { return [] }
            result.append(Chapter(start: seconds, title: title))
        }
        return result.count >= 2 ? result : []
    }

    /// Exercises from chapters: each runs until the next chapter (the last one to the end of the
    /// video). Rests, the intro and the outro are left out; the timeline fills gaps with rests.
    /// "Round 2: Lunges" starts a block named "Round 2"; later exercises stay in it.
    static func draftItems(from chapters: [Chapter], videoLength: Double) -> [DraftItem] {
        var items: [DraftItem] = []
        var block = "Workout"
        for (i, chapter) in chapters.enumerated() {
            let end = i + 1 < chapters.count ? chapters[i + 1].start : videoLength
            guard end > chapter.start else { continue }
            var name = chapter.title
            if let (header, rest) = splitHeader(name) {
                block = header
                name = rest
            }
            if isNotAnExercise(name) { continue }
            items.append(DraftItem(name: name, start: chapter.start, duration: end - chapter.start, block: block))
        }
        return items
    }

    private static func seconds(_ time: String) -> Double? {
        let parts = time.split(separator: ":").compactMap { Int($0) }
        guard parts.count == time.split(separator: ":").count else { return nil }
        return Double(parts.reduce(0) { $0 * 60 + $1 })
    }

    private static let skipWords: Set<String> = [
        "rest", "break", "pause", "recover", "recovery", "water", "transition", "intro", "introduction",
        "outro", "welcome", "end", "finish", "finished", "done", "thanks", "thank you", "rest & water",
        "get ready", "ready", "rest/break",
    ]

    private static func isNotAnExercise(_ name: String) -> Bool {
        let n = name.lowercased().trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        if skipWords.contains(n) { return true }
        let first = n.split(whereSeparator: { !$0.isLetter }).first.map(String.init) ?? ""
        return ["rest", "break", "intro", "outro", "water"].contains(first) && n.split(separator: " ").count <= 3
    }

    /// "Round 2: Lunges" -> ("Round 2", "Lunges"); "Cool down - Child's pose" -> ("Cool down", "Child's pose").
    private static func splitHeader(_ title: String) -> (String, String)? {
        let pattern = #"^((?:round|block|circuit|set|part)\s*\d+|warm[\s-]?up|cool[\s-]?down)\s*[:\-–—|]\s*(.+)$"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return nil }
        let ns = title as NSString
        guard let m = regex.firstMatch(in: title, range: NSRange(location: 0, length: ns.length)) else { return nil }
        return (ns.substring(with: m.range(at: 1)), ns.substring(with: m.range(at: 2)))
    }
}

/// What the watch page says about a video (its player data is JSON inside the HTML).
struct VideoPage {
    let title: String?
    let lengthSeconds: Double?
    let description: String?

    init(html: String) {
        let details = html.range(of: "\"videoDetails\"").map { String(html[$0.lowerBound...]) } ?? ""
        title = Self.jsonString("title", in: details)
        lengthSeconds = Self.jsonString("lengthSeconds", in: details).flatMap(Double.init)
        description = Self.jsonString("shortDescription", in: details)
    }

    private static func jsonString(_ key: String, in text: String) -> String? {
        let pattern = "\"\(key)\":(\"(?:[^\"\\\\]|\\\\.)*\")"
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let ns = text as NSString
        guard let m = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) else { return nil }
        let literal = ns.substring(with: m.range(at: 1))
        return try? JSONDecoder().decode(String.self, from: Data(literal.utf8))
    }
}
