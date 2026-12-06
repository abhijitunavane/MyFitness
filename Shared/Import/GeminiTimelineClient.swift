import Foundation

enum GeminiError: Error, Equatable, LocalizedError {
    case noKey
    case badModel
    case api(String)
    case unreadable
    case network(String)
    case keychain
    case busy

    var errorDescription: String? {
        switch self {
        case .noKey: "Add your Gemini API key in Settings first."
        case .badModel: "That Gemini model name isn't valid."
        case .api(let message): "Gemini said: \(message)"
        case .unreadable: "Gemini's answer couldn't be read. Try again, or build the plan yourself."
        case .network(let message): "Couldn't reach Gemini: \(message)"
        case .keychain: "The key couldn't be saved on this iPhone. Try again."
        case .busy: "Gemini is busy right now (or the free limit for today is used up). Try again in a few minutes, or tap along with the video."
        }
    }
}

/// Asks Google Gemini to watch a public YouTube video and list its exercises with timings.
/// The user's own API key is sent in a header, never in the URL, and is never logged.
enum GeminiTimelineClient {
    static let defaultModel = "gemini-flash-latest"
    private static let base = "https://generativelanguage.googleapis.com/v1beta/"

    static func request(videoID: String, apiKey: String, model: String) throws -> URLRequest {
        guard isValidModel(model), let url = URL(string: base + "models/\(model):generateContent") else {
            throw GeminiError.badModel
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 300
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
        let body: [String: Any] = [
            "contents": [[
                "parts": [
                    // One frame every 2 s instead of every second: exercises last 30 s or more,
                    // and the on-screen timer and the instructor's voice fill in the exact second.
                    ["file_data": ["file_uri": VideoLink.watchURL(videoID).absoluteString],
                     "video_metadata": ["fps": 0.5]],
                    ["text": prompt],
                ],
            ]],
            "generationConfig": [
                "responseMimeType": "application/json",
                "responseSchema": schema,
                "temperature": 0,
                // About a quarter of the tokens per frame; names and timers stay readable.
                "mediaResolution": "MEDIA_RESOLUTION_LOW",
            ],
        ]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        return req
    }

    static let prompt = """
    This is a follow-along workout video. List every exercise interval in the order they happen.
    For each one give its name as the instructor or the on-screen text says it (add R or L for a \
    one-sided exercise), the second of the video where the exercise starts and the second where it \
    ends. Times are seconds from the start of the video; use the on-screen timer if there is one. \
    Leave out the intro, rests, water breaks and the outro: list only the work intervals. Give \
    each exercise a block name such as "Warm-up", "Round 1", "Round 2" or "Cool-down". Also say \
    whether the workout uses dumbbells, and give a short title for the workout.
    """

    static let schema: [String: Any] = [
        "type": "OBJECT",
        "properties": [
            "title": ["type": "STRING"],
            "usesDumbbells": ["type": "BOOLEAN"],
            "exercises": [
                "type": "ARRAY",
                "items": [
                    "type": "OBJECT",
                    "properties": [
                        "name": ["type": "STRING"],
                        "block": ["type": "STRING"],
                        "start": ["type": "NUMBER"],
                        "end": ["type": "NUMBER"],
                    ],
                    "required": ["name", "start", "end"],
                ],
            ],
        ],
        "required": ["exercises"],
    ]

    private struct Answer: Decodable {
        struct Exercise: Decodable {
            let name: String
            let block: String?
            let start: Double
            let end: Double
        }
        let title: String?
        let usesDumbbells: Bool?
        let exercises: [Exercise]
    }

    /// Reads Gemini's reply. Exercises without a name or with no length are dropped.
    static func draft(from data: Data, videoID: String, videoLength: Double, fallbackTitle: String) throws -> TimelineDraft {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw GeminiError.unreadable }
        if let error = json["error"] as? [String: Any] {
            throw GeminiError.api(error["message"] as? String ?? "Unknown error")
        }
        let parts = ((json["candidates"] as? [[String: Any]])?.first?["content"] as? [String: Any])?["parts"] as? [[String: Any]]
        let text = parts?.compactMap { $0["text"] as? String }.joined() ?? ""
        guard let answer = try? JSONDecoder().decode(Answer.self, from: Data(text.utf8)) else { throw GeminiError.unreadable }
        let items = answer.exercises.compactMap { e -> DraftItem? in
            let name = e.name.trimmingCharacters(in: .whitespacesAndNewlines)
            let end = videoLength > 0 ? min(e.end, videoLength) : e.end
            guard !name.isEmpty, e.start >= 0, end > e.start else { return nil }
            let block = e.block?.trimmingCharacters(in: .whitespaces)
            return DraftItem(name: name, start: e.start, duration: end - e.start,
                             block: block?.isEmpty == false ? block! : "Workout")
        }
        let title = answer.title?.trimmingCharacters(in: .whitespacesAndNewlines)
        return TimelineDraft(videoID: videoID, title: title?.isEmpty == false ? title! : fallbackTitle,
                             videoLength: videoLength, usesDumbbells: answer.usesDumbbells ?? false, items: items)
    }

    /// Tried in turn after the chosen model when Gemini is busy: each has its own capacity and
    /// its own free limit, and all of them can watch a video.
    static let fallbackModels = ["gemini-flash-latest", "gemini-2.5-flash", "gemini-flash-lite-latest"]

    /// Overloaded (500/503) or over this model's limit (429): worth asking another model.
    static func isBusy(status: Int, data: Data) -> Bool {
        [429, 500, 503].contains(status)
    }

    /// Sends a request and gives back the body and the HTTP status; tests replace it.
    typealias Send = (URLRequest) async throws -> (Data, Int)

    static let urlSession: Send = { req in
        let (data, response) = try await URLSession.shared.data(for: req)
        return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
    }

    static func fetchDraft(videoID: String, apiKey: String, model: String, videoLength: Double,
                           fallbackTitle: String, send: Send = urlSession) async throws -> TimelineDraft {
        var models = [model]
        for m in fallbackModels where !models.contains(m) { models.append(m) }
        for m in models {
            let req = try request(videoID: videoID, apiKey: apiKey, model: m)
            let data: Data, status: Int
            do { (data, status) = try await send(req) } catch {
                throw GeminiError.network(error.localizedDescription)
            }
            if isBusy(status: status, data: data) { continue }
            return try draft(from: data, videoID: videoID, videoLength: videoLength, fallbackTitle: fallbackTitle)
        }
        throw GeminiError.busy
    }

    /// Checks the key by listing the models it can use, and picks the best one for this job.
    static func checkKey(_ apiKey: String) async throws -> String {
        var req = URLRequest(url: URL(string: base + "models?pageSize=200")!)
        req.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
        let data: Data
        do { (data, _) = try await URLSession.shared.data(for: req) } catch {
            throw GeminiError.network(error.localizedDescription)
        }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw GeminiError.unreadable }
        if let error = json["error"] as? [String: Any] { throw GeminiError.api(error["message"] as? String ?? "Unknown error") }
        let models = (json["models"] as? [[String: Any]] ?? []).filter {
            ($0["supportedGenerationMethods"] as? [String])?.contains("generateContent") ?? true
        }
        return preferredModel(from: models.compactMap { $0["name"] as? String })
    }

    /// The newest general "flash" model (fast and cheap, and it watches video), else the alias.
    static func preferredModel(from names: [String]) -> String {
        let excluded = ["lite", "image", "tts", "live", "audio", "embedding", "thinking", "8b"]
        let candidates = names
            .map { $0.hasPrefix("models/") ? String($0.dropFirst(7)) : $0 }
            .filter { $0.hasPrefix("gemini-") && $0.contains("flash") && !excluded.contains(where: $0.contains) }
        func version(_ name: String) -> Double {
            Double(name.dropFirst("gemini-".count).prefix { $0.isNumber || $0 == "." }) ?? 0
        }
        let best = candidates.max { a, b in
            let (va, vb) = (version(a), version(b))
            if va != vb { return va < vb }
            return a.contains("preview") && !b.contains("preview")   // same version: prefer the stable one
        }
        return best ?? defaultModel
    }

    static func isValidModel(_ model: String) -> Bool {
        !model.isEmpty && model.unicodeScalars.allSatisfy {
            ("a"..."z").contains($0) || ("0"..."9").contains($0) || $0 == "-" || $0 == "."
        }
    }
}
