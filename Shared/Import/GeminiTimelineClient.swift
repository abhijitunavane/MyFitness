import Foundation
import OSLog

private let log = Logger(subsystem: "com.abhicodes.myfitness", category: "gemini")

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
    /// Full Flash reads on-screen timers and names more reliably than Flash-Lite. Its free
    /// allowance is smaller (20 requests a day against 500), so Lite takes over when it runs out.
    static let defaultModel = "gemini-flash-latest"
    private static let base = "https://generativelanguage.googleapis.com/v1beta/"

    static func request(videoID: String, apiKey: String, model: String) throws -> URLRequest {
        guard isValidModel(model), let url = URL(string: base + "models/\(model):streamGenerateContent?alt=sse") else {
            throw GeminiError.badModel
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        // With streaming this is the longest silence allowed; Gemini says nothing until it has
        // watched the whole video.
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
    This is a follow-along workout video. Describe how it is built, as blocks. A block is a run of \
    exercises with the same rhythm: every exercise lasts the same time with the same rest between. \
    Start a new block wherever that rhythm changes or there is a longer break, for example \
    "Warm-up", "Round 1", "Set 2", "Cool-down". The cool-down is always its own block.
    For each block give:
    - name: the block's name.
    - start: the moment in the video (M:SS, the video's own playback time, not an on-screen \
    countdown) when the block's first exercise begins.
    - breakBeforeSeconds: the rest just before the block's first exercise.
    - workSeconds: how long each exercise lasts. Read it from the on-screen countdown if there is one.
    - restSeconds: the rest between exercises inside the block; 0 if they follow straight on.
    - exercises: every exercise in order, named as the instructor or the on-screen text says it \
    (add R or L for a one-sided exercise). If exercises repeat in a later round, list them again there.
    Leave out the intro, rests, water breaks and the outro. Also say whether the workout uses \
    dumbbells, and give a short title for the workout.
    """

    /// The answer's shape for the streamed request (Gemini's own schema form).
    static let schema: [String: Any] = [
        "type": "OBJECT",
        "properties": [
            "title": ["type": "STRING"],
            "usesDumbbells": ["type": "BOOLEAN"],
            "blocks": [
                "type": "ARRAY",
                "items": [
                    "type": "OBJECT",
                    "properties": [
                        "name": ["type": "STRING"],
                        "start": ["type": "STRING"],
                        "breakBeforeSeconds": ["type": "NUMBER"],
                        "workSeconds": ["type": "NUMBER"],
                        "restSeconds": ["type": "NUMBER"],
                        "exercises": ["type": "ARRAY", "items": ["type": "STRING"]],
                    ],
                    "required": ["name", "workSeconds", "restSeconds", "exercises"],
                ],
            ],
        ],
        "required": ["blocks"],
    ]

    private struct Answer: Decodable {
        struct Block: Decodable {
            let name: String?
            let start: String?
            let breakBeforeSeconds: Double?
            let workSeconds: Double
            let restSeconds: Double?
            let exercises: [String]
        }
        /// The older answer: each exercise with its own times.
        struct Exercise: Decodable {
            let name: String
            let block: String?
            let start: Double
            let end: Double
        }
        let title: String?
        let usesDumbbells: Bool?
        let blocks: [Block]?
        let exercises: [Exercise]?
    }

    /// Reads Gemini's reply. Exercises without a name or with no length are dropped.
    static func draft(from data: Data, videoID: String, videoLength: Double, fallbackTitle: String) throws -> TimelineDraft {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw GeminiError.unreadable }
        if let error = json["error"] as? [String: Any] {
            throw GeminiError.api(error["message"] as? String ?? "Unknown error")
        }
        return try draft(fromText: text(of: json), videoID: videoID, videoLength: videoLength, fallbackTitle: fallbackTitle)
    }

    /// The text in one reply, or in one piece of a streamed reply.
    private static func text(of json: [String: Any]) -> String {
        let parts = ((json["candidates"] as? [[String: Any]])?.first?["content"] as? [String: Any])?["parts"] as? [[String: Any]]
        return parts?.compactMap { $0["text"] as? String }.joined() ?? ""
    }

    /// Reads the JSON plan Gemini wrote.
    static func draft(fromText text: String, videoID: String, videoLength: Double, fallbackTitle: String) throws -> TimelineDraft {
        guard let answer = try? JSONDecoder().decode(Answer.self, from: Data(text.utf8)),
              answer.blocks != nil || answer.exercises != nil else { throw GeminiError.unreadable }
        // Blocks: the times are worked out here. Not cut at the video's end, so a plan that
        // doesn't fit shows up as a problem in the editor.
        let blocks = (answer.blocks ?? []).map {
            PlanBlock(name: $0.name ?? "", start: $0.start.flatMap { Double(clock: $0) }, breakBefore: $0.breakBeforeSeconds,
                      work: $0.workSeconds, rest: $0.restSeconds ?? 0, exercises: $0.exercises)
        }
        let items = answer.blocks != nil ? PlanBlock.layout(blocks) : (answer.exercises ?? []).compactMap { e -> DraftItem? in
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

    /// Used when the key's model list can't be read.
    static let fallbackModels = ["gemini-flash-latest", "gemini-flash-lite-latest"]
    /// At most this many requests for one video, so a bad day doesn't take ages or use up the
    /// free allowance.
    static let maxAttempts = 5
    /// Waits before asking a busy model again.
    static let backoff: [Double] = [5, 15]

    enum Retry: Equatable {
        case sameModel(after: Double)
        case anotherModel
        case giveUp
    }

    /// What to do after a failed request. Busy (500/503): wait and ask the same model again, twice,
    /// then another model. Over the per-minute limit (429): wait as long as Google says, if that's
    /// short. Daily limit used up, or the model is retired (404): another model at once (each model
    /// has its own allowance). Anything else, such as a bad key: stop.
    static func retry(status: Int, body: Data, retriesSoFar: Int) -> Retry {
        let error = (try? JSONSerialization.jsonObject(with: body) as? [String: Any])?["error"] as? [String: Any]
        let message = (error?["message"] as? String ?? "").lowercased()
        let details = error?["details"] as? [[String: Any]] ?? []
        switch status {
        case 500, 502, 503, 504:
            return retriesSoFar < backoff.count ? .sameModel(after: backoff[retriesSoFar]) : .anotherModel
        case 429:
            let quotas = details.flatMap { $0["violations"] as? [[String: Any]] ?? [] }.compactMap { $0["quotaId"] as? String }
            if quotas.contains(where: { $0.contains("PerDay") }) || message.contains("per day") { return .anotherModel }
            let delay = details.compactMap { $0["retryDelay"] as? String }.first
                .flatMap { Double($0.trimmingCharacters(in: CharacterSet(charactersIn: "s"))) } ?? 20
            return retriesSoFar < backoff.count && delay <= 60 ? .sameModel(after: delay) : .anotherModel
        case 404:
            return .anotherModel
        case 400 where message.contains("no longer available") || message.contains("is not found") || message.contains("not supported"):
            return .anotherModel
        default:
            return .giveUp
        }
    }

    /// Sends a request and gives back the HTTP status and the reply line by line; tests replace it.
    typealias Send = (URLRequest) async throws -> (status: Int, lines: AsyncThrowingStream<String, Error>)

    static let urlSession: Send = { req in
        let (bytes, response) = try await URLSession.shared.bytes(for: req)
        let lines = AsyncThrowingStream<String, Error> { c in
            let task = Task {
                do { for try await line in bytes.lines { c.yield(line) }; c.finish() } catch { c.finish(throwing: error) }
            }
            c.onTermination = { _ in task.cancel() }
        }
        return ((response as? HTTPURLResponse)?.statusCode ?? 0, lines)
    }

    private enum Reply {
        case text(String)
        case failed(status: Int, body: Data)
    }

    /// Reads a streamed reply ("data: {…}" lines), telling `onFound` how many exercises have
    /// arrived so far. An error can come as the whole body or as a line partway through.
    private static func collect(status: Int, lines: AsyncThrowingStream<String, Error>,
                                onFound: (Int) async -> Void) async throws -> Reply {
        guard status == 200 else {
            var body = ""
            for try await line in lines { body += line + "\n" }
            return .failed(status: status, body: errorBody(Data(body.utf8)))
        }
        var text = ""
        var found = 0
        for try await line in lines {
            guard line.hasPrefix("data:") else { continue }
            let payload = Data(line.dropFirst(5).trimmingCharacters(in: .whitespaces).utf8)
            guard let json = try? JSONSerialization.jsonObject(with: payload) as? [String: Any] else { continue }
            if let error = json["error"] as? [String: Any] {
                return .failed(status: error["code"] as? Int ?? 500, body: payload)
            }
            text += self.text(of: json)
            let count = exercisesSoFar(in: text)
            if count != found { found = count; await onFound(count) }
        }
        return .text(text)
    }

    /// How many exercise names a partly written answer holds so far: the strings in each
    /// "exercises" list.
    static func exercisesSoFar(in text: String) -> Int {
        text.components(separatedBy: "\"exercises\"").dropFirst().reduce(0) { count, part in
            guard let open = part.firstIndex(of: "[") else { return count }
            let list = part[part.index(after: open)...].prefix { $0 != "]" }
            return count + list.split(separator: "\"", omittingEmptySubsequences: false).count / 2
        }
    }

    /// An error reply's message, for the log (never holds the key).
    private static func message(in body: Data) -> String {
        let error = (try? JSONSerialization.jsonObject(with: body) as? [String: Any])?["error"] as? [String: Any]
        return error?["message"] as? String ?? String(decoding: body.prefix(300), as: UTF8.self)
    }

    /// The streaming endpoint may wrap an error in a list; this unwraps it.
    private static func errorBody(_ data: Data) -> Data {
        guard let list = try? JSONSerialization.jsonObject(with: data) as? [Any], let first = list.first,
              let unwrapped = try? JSONSerialization.data(withJSONObject: first) else { return data }
        return unwrapped
    }

    /// Asks the chosen model, as a background job on Google's side where the model can run one
    /// (so a dropped connection or a locked phone doesn't lose the work), else as a streamed
    /// request. When it's busy, waits and asks again, then tries the best other models the key
    /// can use. `onProgress` feeds the waiting screen.
    static func fetchDraft(videoID: String, apiKey: String, model: String, videoLength: Double,
                           fallbackTitle: String, send: @escaping Send = urlSession,
                           sleep: (Double) async throws -> Void = { try await Task.sleep(for: .seconds($0)) },
                           onProgress: @MainActor (GeminiProgress) -> Void = { _ in }) async throws -> TimelineDraft {
        var model = model
        var givenUp: [String] = []
        var others: [String]?
        var retries = 0
        var streamOnly: Set<String> = []        // models that refused a background job
        var wholeOnly: Set<String> = []         // models that refused the video as two clips
        for attempt in 1...maxAttempts {
            await onProgress(.asking(model: model))
            let reply: Reply
            var split = false                       // this attempt sent the video as two clips
            do {
                split = !streamOnly.contains(model) && isSplit(videoLength) && !wholeOnly.contains(model)
                if !streamOnly.contains(model),
                   let job = try await backgroundJob(videoID: videoID, apiKey: apiKey, model: model,
                                                     videoLength: videoLength, wholeOnly: &wholeOnly, send: send, sleep: sleep, onProgress: onProgress) {
                    reply = job
                } else {
                    streamOnly.insert(model)
                    split = false
                    let (status, lines) = try await send(try request(videoID: videoID, apiKey: apiKey, model: model))
                    reply = try await collect(status: status, lines: lines) { await onProgress(.found($0)) }
                }
            } catch let error as GeminiError {
                throw error
            } catch {
                if Task.isCancelled || error is CancellationError { throw CancellationError() }
                throw GeminiError.network(error.localizedDescription)
            }
            split = split && !wholeOnly.contains(model)     // false if the two clips were refused at once
            let status: Int, body: Data
            switch reply {
            case .text(let text):
                let result = try? draft(fromText: text, videoID: videoID, videoLength: videoLength, fallbackTitle: fallbackTitle)
                if let result, !result.items.isEmpty || !split { return result }
                guard split, attempt < maxAttempts else {
                    if let result { return result }
                    throw GeminiError.unreadable
                }
                // Two clips gave nothing usable: maybe Gemini couldn't see them. Try the whole video.
                log.notice("\(model, privacy: .public): two clips gave no plan; trying the whole video")
                wholeOnly.insert(model)
                continue
            case .failed(let s, let b): (status, body) = (s, b)
            }
            log.notice("\(model, privacy: .public) failed with \(status): \(Self.message(in: body), privacy: .public)")
            if split, status == 400, attempt < maxAttempts {
                // The two clips were accepted but failed while running: try the whole video.
                wholeOnly.insert(model)
                continue
            }
            let next = retry(status: status, body: body, retriesSoFar: retries)
            if next == .giveUp {
                return try draft(from: body, videoID: videoID, videoLength: videoLength, fallbackTitle: fallbackTitle)
            }
            guard attempt < maxAttempts else { break }
            switch next {
            case .giveUp: break
            case .sameModel(let seconds):
                retries += 1
                await onProgress(.waiting(seconds: seconds))
                try await sleep(seconds)
            case .anotherModel:
                givenUp.append(model)
                if others == nil {
                    let names = (try? await modelNames(apiKey: apiKey, send: send)) ?? []
                    others = names.isEmpty ? fallbackModels : rankedModels(from: names)
                }
                guard let next = others?.first(where: { !givenUp.contains($0) }) else { throw GeminiError.busy }
                model = next
                retries = 0
            }
        }
        throw GeminiError.busy
    }

    // MARK: Background jobs (the Interactions API)

    /// How often a background job is checked, and for how long at most (15 minutes).
    static let pollInterval: Double = 5
    static let maxPolls = 180
    /// Checks in a row that may fail (no signal, the app asleep) before giving up on the job.
    static let maxOfflinePolls = 36

    /// The first part of a video, seen every second at high resolution: where the rhythm, the
    /// countdown and the first start are read.
    static let sharpSeconds: Double = 180

    /// The request that starts a background job, with the plan back as JSON. A video longer than
    /// the sharp part (by a minute or more) goes as two clips: the start every second at high
    /// resolution, the rest a frame every 2 s at low resolution. Otherwise, or with `split` off,
    /// the whole video goes at low resolution, a frame every 2 s.
    static func interactionRequest(videoID: String, apiKey: String, model: String, videoLength: Double = 0,
                                   split: Bool = true) throws -> URLRequest {
        guard isValidModel(model) else { throw GeminiError.badModel }
        var req = URLRequest(url: URL(string: base + "interactions")!)
        req.httpMethod = "POST"
        req.timeoutInterval = 60
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
        let uri = VideoLink.watchURL(videoID).absoluteString
        let cut = "\(Int(sharpSeconds))s"
        let videos: [[String: Any]] = split && isSplit(videoLength) ? [
            ["type": "video", "uri": uri, "resolution": "high",
             "processing": ["type": "static", "start_offset": "0s", "end_offset": cut, "fps": 1]],
            ["type": "text", "text": "The next clip is the same video, continuing from \(Int(sharpSeconds) / 60):00. "
                + "Give every time counted from the start of the whole video, not from the start of a clip."],
            ["type": "video", "uri": uri, "resolution": "low",
             "processing": ["type": "static", "start_offset": cut, "fps": 0.5]],
        ] : [
            ["type": "video", "uri": uri, "resolution": "low", "processing": ["type": "static", "fps": 0.5]],
        ]
        let body: [String: Any] = [
            "model": model,
            "background": true,
            "input": videos + [["type": "text", "text": prompt]],
            "response_format": ["type": "text", "mime_type": "application/json", "schema": jsonSchema],
        ]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        return req
    }

    /// Whether a video this long is sent as two clips.
    static func isSplit(_ videoLength: Double) -> Bool { videoLength >= sharpSeconds + 60 }

    /// `schema` in JSON Schema form, as the Interactions API takes it.
    static let jsonSchema: [String: Any] = [
        "type": "object",
        "properties": [
            "title": ["type": "string"],
            "usesDumbbells": ["type": "boolean"],
            "blocks": [
                "type": "array",
                "items": [
                    "type": "object",
                    "properties": [
                        "name": ["type": "string"],
                        "start": ["type": "string", "description": "M:SS of the video when the first exercise begins"],
                        "breakBeforeSeconds": ["type": "number"],
                        "workSeconds": ["type": "number"],
                        "restSeconds": ["type": "number"],
                        "exercises": ["type": "array", "items": ["type": "string"]],
                    ],
                    "required": ["name", "workSeconds", "restSeconds", "exercises"],
                ],
            ],
        ],
        "required": ["blocks"],
    ]

    private static func jobRequest(_ id: String, apiKey: String, cancel: Bool = false) -> URLRequest {
        var req = URLRequest(url: URL(string: base + "interactions/\(id)" + (cancel ? "/cancel" : ""))!)
        req.httpMethod = cancel ? "POST" : "GET"
        req.timeoutInterval = 30
        req.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
        return req
    }

    /// A job ID goes into a URL path, so only plain characters are accepted.
    private static func isValidJobID(_ id: String) -> Bool {
        !id.isEmpty && id.count < 200 && id.unicodeScalars.allSatisfy {
            CharacterSet.alphanumerics.contains($0) && $0.isASCII || "-_.".unicodeScalars.contains($0)
        }
    }

    private static func body(_ send: Send, _ req: URLRequest) async throws -> (Int, Data) {
        let (status, lines) = try await send(req)
        var text = ""
        for try await line in lines { text += line + "\n" }
        return (status, Data(text.utf8))
    }

    /// Runs the request as a job on Google's side and checks on it every few seconds, so a dropped
    /// connection only means checking again. Nil when the model can't run a job (it's streamed
    /// instead). A cancel also stops the job.
    /// `wholeOnly` holds the models that refused two clips, so they get the whole video next time.
    private static func backgroundJob(videoID: String, apiKey: String, model: String, videoLength: Double,
                                      wholeOnly: inout Set<String>,
                                      send: @escaping Send, sleep: (Double) async throws -> Void,
                                      onProgress: @MainActor (GeminiProgress) -> Void) async throws -> Reply? {
        let split = isSplit(videoLength) && !wholeOnly.contains(model)
        var (status, created) = try await body(send, try interactionRequest(videoID: videoID, apiKey: apiKey, model: model,
                                                                            videoLength: videoLength, split: split))
        if status == 400, split {
            // Two clips of one video may be refused: send it whole before giving up on a job.
            wholeOnly.insert(model)
            (status, created) = try await body(send, try interactionRequest(videoID: videoID, apiKey: apiKey, model: model,
                                                                            videoLength: videoLength, split: false))
        }
        if status == 400 { return nil }
        guard status == 200 else { return .failed(status: status, body: errorBody(created)) }
        guard let json = try? JSONSerialization.jsonObject(with: created) as? [String: Any],
              let id = json["id"] as? String, isValidJobID(id) else { return nil }
        await onProgress(.onGooglesSide)
        var offline = 0
        do {
            for _ in 0..<maxPolls {
                try await sleep(pollInterval)
                let s: Int, b: Data
                do { (s, b) = try await body(send, jobRequest(id, apiKey: apiKey)) } catch {
                    if Task.isCancelled { throw CancellationError() }
                    offline += 1
                    if offline > maxOfflinePolls { throw GeminiError.network(error.localizedDescription) }
                    continue
                }
                offline = 0
                if s == 429 || s >= 500 { continue }       // checking is busy; the job itself goes on
                guard s == 200, let job = try? JSONSerialization.jsonObject(with: b) as? [String: Any] else {
                    return .failed(status: s, body: errorBody(b))
                }
                switch job["status"] as? String {
                case "completed", "incomplete": return .text(outputText(of: job))
                case "failed": return jobFailure(job)
                case "cancelled": throw CancellationError()
                default: continue
                }
            }
        } catch {
            if Task.isCancelled || error is CancellationError {
                let cancel = jobRequest(id, apiKey: apiKey, cancel: true)
                Task.detached { _ = try? await body(send, cancel) }
            }
            throw error
        }
        Task.detached { _ = try? await body(send, jobRequest(id, apiKey: apiKey, cancel: true)) }
        return .failed(status: 408, body: Data(#"{"error":{"code":408,"message":"Gemini took more than 15 minutes. Try again later, or tap along with the video."}}"#.utf8))
    }

    /// The answer's text: the "model_output" steps of a finished job.
    private static func outputText(of job: [String: Any]) -> String {
        if let text = job["output_text"] as? String { return text }
        return (job["steps"] as? [[String: Any]] ?? [])
            .filter { $0["type"] as? String == "model_output" }
            .flatMap { $0["content"] as? [[String: Any]] ?? [] }
            .compactMap { $0["type"] as? String == "text" ? $0["text"] as? String : nil }
            .joined()
    }

    /// A failed job as an HTTP-style error, so the usual retry rules apply: over a limit → 429,
    /// Google busy → 503, anything else → shown as it is.
    private static func jobFailure(_ job: [String: Any]) -> Reply {
        let error = (job["errors"] as? [[String: Any]])?.first ?? [:]
        let code = (error["code"] as? String ?? "").uppercased()
        let message = error["message"] as? String ?? "The job failed."
        let status = code.contains("RESOURCE_EXHAUSTED") || code.contains("429") ? 429
            : ["UNAVAILABLE", "INTERNAL", "DEADLINE_EXCEEDED", "503", "500"].contains(where: code.contains) ? 503
            : 400
        let body = (try? JSONSerialization.data(withJSONObject: ["error": ["code": status, "message": message]])) ?? Data()
        return .failed(status: status, body: body)
    }

    /// The models this key may call for `generateContent`, without the "models/" prefix.
    static func modelNames(apiKey: String, send: Send = urlSession) async throws -> [String] {
        var req = URLRequest(url: URL(string: base + "models?pageSize=200")!)
        req.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
        var body = ""
        do {
            for try await line in try await send(req).lines { body += line + "\n" }
        } catch {
            throw GeminiError.network(error.localizedDescription)
        }
        let data = Data(body.utf8)
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw GeminiError.unreadable }
        if let error = json["error"] as? [String: Any] { throw GeminiError.api(error["message"] as? String ?? "Unknown error") }
        return (json["models"] as? [[String: Any]] ?? [])
            .filter { ($0["supportedGenerationMethods"] as? [String])?.contains("generateContent") ?? true }
            .compactMap { $0["name"] as? String }
            .map { $0.hasPrefix("models/") ? String($0.dropFirst(7)) : $0 }
    }

    /// Checks the key by listing the models it can use, and picks the best one for this job.
    static func checkKey(_ apiKey: String) async throws -> String {
        preferredModel(from: try await modelNames(apiKey: apiKey))
    }

    /// Every "flash" model that can watch a video, best first: the newest full Flash (it reads
    /// timers most reliably), then the Lite models (500 free requests a day, so they take over
    /// when full Flash's 20 run out), then older full Flash models, which likely have the same
    /// small allowance. Within each group: newest version, then stable before preview.
    static func rankedModels(from names: [String]) -> [String] {
        let excluded = ["image", "tts", "live", "audio", "embedding", "thinking", "8b"]
        func version(_ name: String) -> Double {
            Double(name.dropFirst("gemini-".count).prefix { $0.isNumber || $0 == "." }) ?? 0
        }
        let sorted = names
            .map { $0.hasPrefix("models/") ? String($0.dropFirst(7)) : $0 }
            .filter { $0.hasPrefix("gemini-") && $0.contains("flash") && !excluded.contains(where: $0.contains) }
            .sorted { a, b in
                let (va, vb) = (version(a), version(b))
                if va != vb { return va > vb }
                if a.contains("lite") != b.contains("lite") { return !a.contains("lite") }
                if a.contains("preview") != b.contains("preview") { return !a.contains("preview") }
                return a < b
            }
        guard let best = sorted.first(where: { !$0.contains("lite") }) else { return sorted }
        let rest = sorted.filter { $0 != best }
        return [best] + rest.filter { $0.contains("lite") } + rest.filter { !$0.contains("lite") }
    }

    /// The best model for this job from the key's list (see `rankedModels`), else the alias.
    static func preferredModel(from names: [String]) -> String {
        rankedModels(from: names).first ?? defaultModel
    }

    static func isValidModel(_ model: String) -> Bool {
        !model.isEmpty && model.unicodeScalars.allSatisfy {
            ("a"..."z").contains($0) || ("0"..."9").contains($0) || $0 == "-" || $0 == "."
        }
    }
}

/// What the waiting screen hears while Gemini works.
enum GeminiProgress: Equatable {
    case asking(model: String)
    case found(Int)
    case waiting(seconds: Double)
    /// The work is running as a job on Google's side.
    case onGooglesSide
}

/// The waiting screen's state: which model is being asked and one line on how it's going.
struct GeminiWaitStatus: Equatable {
    var model: String?
    var found = 0
    var retryAt: Date?
    var onGooglesSide = false

    mutating func apply(_ progress: GeminiProgress, now: Date = .now) {
        switch progress {
        case .asking(let m): model = m; found = 0; retryAt = nil; onGooglesSide = false
        case .found(let n): found = n
        case .waiting(let seconds): retryAt = now.addingTimeInterval(seconds)
        case .onGooglesSide: onGooglesSide = true
        }
    }

    func line(now: Date = .now) -> String? {
        if let retryAt {
            return "Gemini is busy. Trying again in \(max(0, Int(retryAt.timeIntervalSince(now).rounded(.up)))) s"
        }
        if onGooglesSide { return "Running on Google's side: it carries on if the phone locks" }
        guard found > 0 else { return nil }
        return found == 1 ? "Found 1 exercise so far" : "Found \(found) exercises so far"
    }
}
