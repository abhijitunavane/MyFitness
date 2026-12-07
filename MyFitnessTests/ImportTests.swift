import Foundation
import Testing

@Suite("Video links")
struct VideoLinkTests {
    @Test(arguments: [
        "https://www.youtube.com/watch?v=cbKkB3POqaY",
        "https://youtube.com/watch?feature=share&v=cbKkB3POqaY&t=30s",
        "https://m.youtube.com/watch?v=cbKkB3POqaY",
        "https://youtu.be/cbKkB3POqaY",
        "https://youtu.be/cbKkB3POqaY?si=abc123",
        "https://www.youtube.com/shorts/cbKkB3POqaY",
        "https://www.youtube.com/embed/cbKkB3POqaY",
        "https://www.youtube.com/live/cbKkB3POqaY?feature=share",
        "youtube.com/watch?v=cbKkB3POqaY",
        "  cbKkB3POqaY  ",
    ])
    func findsTheVideoID(_ link: String) {
        #expect(VideoLink.id(from: link) == "cbKkB3POqaY")
    }

    @Test(arguments: [
        "", "hello", "https://vimeo.com/123456789", "https://www.youtube.com/watch?v=short",
        "https://www.youtube.com/@growingannanas", "https://example.com/watch?v=cbKkB3POqaY",
    ])
    func rejectsOtherLinks(_ link: String) {
        #expect(VideoLink.id(from: link) == nil)
    }
}

@Suite("Chapters in a description")
struct ChapterParserTests {
    @Test func readsChaptersIntoExercisesAndRests() {
        let description = """
        Join me for a quick workout!
        0:00 Intro
        0:15 Squats
        0:55 Rest
        1:05 Push Ups
        1:45 Break
        1:55 Lunges
        2:35 Outro
        Follow me on Instagram
        """
        let chapters = ChapterParser.chapters(in: description)
        #expect(chapters.count == 7)
        let items = ChapterParser.draftItems(from: chapters, videoLength: 180)
        #expect(items.map(\.name) == ["Squats", "Push Ups", "Lunges"])
        #expect(items.map(\.start) == [15, 65, 115])
        #expect(items.map(\.duration) == [40, 40, 40])
    }

    @Test func understandsHoursAndOtherSeparators() {
        let chapters = ChapterParser.chapters(in: """
        00:00 - Warm up
        (12:30) Burpees
        1:02:03 | Plank
        """)
        #expect(chapters.map(\.start) == [0, 750, 3723])
        #expect(chapters.map(\.title) == ["Warm up", "Burpees", "Plank"])
    }

    @Test func lastChapterRunsToTheEndOfTheVideo() {
        let items = ChapterParser.draftItems(from: ChapterParser.chapters(in: "0:00 Jacks\n1:00 Squats"), videoLength: 150)
        #expect(items.last?.duration == 90)
    }

    @Test func needsAtLeastTwoChaptersInOrder() {
        #expect(ChapterParser.chapters(in: "0:30 Squats").isEmpty)
        #expect(ChapterParser.chapters(in: "Starts at 0:30 and 1:00 in the text").isEmpty)
        #expect(ChapterParser.chapters(in: "2:00 B\n1:00 A").isEmpty)        // out of order: not chapters
        #expect(ChapterParser.chapters(in: "no times at all").isEmpty)
    }

    @Test func roundHeadersBecomeBlocks() {
        let items = ChapterParser.draftItems(from: ChapterParser.chapters(in: """
        0:00 Squats
        0:40 Rest
        0:50 Round 2: Lunges
        1:30 Cool down - Child's pose
        """), videoLength: 120)
        #expect(items.map(\.name) == ["Squats", "Lunges", "Child's pose"])
        #expect(items.map(\.block) == ["Workout", "Round 2", "Cool down"])
    }
}

@Suite("Video page")
struct VideoPageTests {
    @Test func readsLengthAndDescriptionFromTheWatchPage() {
        let html = #"""
        <script>var ytInitialPlayerResponse = {"videoDetails":{"videoId":"cbKkB3POqaY","title":"28 MIN HIIT","lengthSeconds":"1699","shortDescription":"Line one\n0:15 Squats \"fast\"\n1:00 Rest & water"}};</script>
        """#
        let page = VideoPage(html: html)
        #expect(page.lengthSeconds == 1699)
        #expect(page.title == "28 MIN HIIT")
        #expect(page.description == "Line one\n0:15 Squats \"fast\"\n1:00 Rest & water")
    }

    @Test func copesWithAPageWithoutDetails() {
        let page = VideoPage(html: "<html>consent</html>")
        #expect(page.lengthSeconds == nil)
        #expect(page.description == nil)
    }
}

@Suite("Timeline draft")
struct TimelineDraftTests {
    private func draft(_ items: [DraftItem], length: Double = 300) -> TimelineDraft {
        TimelineDraft(videoID: "abcdefghijk", title: "Test", videoLength: length, usesDumbbells: false, items: items)
    }

    @Test func aGoodDraftBecomesATimeline() throws {
        let d = draft([DraftItem(name: "A", start: 10, duration: 30), DraftItem(name: "B", start: 50, duration: 30)])
        #expect(d.problems.isEmpty)
        let t = try #require(d.timeline)
        #expect(t.exerciseCount == 2)
        #expect(t.segments.map(\.kind) == [.work, .rest, .work])
    }

    @Test func findsProblems() {
        #expect(draft([]).problems == [.noExercises])
        #expect(draft([DraftItem(name: " ", start: 0, duration: 30)]).problems == [.unnamed(1)])
        #expect(draft([DraftItem(name: "A", start: 0, duration: 0)]).problems == [.tooShort(1)])
        #expect(draft([DraftItem(name: "A", start: 290, duration: 30)]).problems == [.pastTheEnd(1)])
        #expect(draft([DraftItem(name: "A", start: 0, duration: 30), DraftItem(name: "B", start: 20, duration: 30)])
            .problems == [.overlaps(2)])
        #expect(draft([DraftItem(name: "A", start: 0, duration: 30)]).timeline != nil)
        #expect(draft([]).timeline == nil)
    }

    @Test func problemsAreCheckedInTimeOrder() {
        let d = draft([DraftItem(name: "B", start: 20, duration: 30), DraftItem(name: "A", start: 0, duration: 30)])
        #expect(d.problems == [.overlaps(2)])   // B is the 2nd in time
    }

    @Test func regularPatternFillsExercises() {
        var d = draft([], length: 600)
        d.fillPattern(firstStart: 15, work: 40, rest: 20, count: 3)
        #expect(d.items.map(\.start) == [15, 75, 135])
        #expect(d.items.map(\.duration) == [40, 40, 40])
        #expect(d.items.map(\.name) == ["Exercise 1", "Exercise 2", "Exercise 3"])
    }

    @Test func patternKeepsNamesAlreadyTyped() {
        var d = draft([DraftItem(name: "Squats", start: 0, duration: 10)], length: 600)
        d.fillPattern(firstStart: 0, work: 30, rest: 10, count: 2)
        #expect(d.items.map(\.name) == ["Squats", "Exercise 2"])
    }

    @Test func patternStopsAtTheEndOfTheVideo() {
        var d = draft([], length: 100)
        d.fillPattern(firstStart: 0, work: 40, rest: 10, count: 5)
        #expect(d.items.count == 2)
    }

    @Test func editingABuiltInGivesBackItsSegments() {
        let t = WorkoutTimeline(videoID: "abcdefghijk", title: "T", videoLength: 300, usesDumbbells: true, segments: [
            Segment(kind: .work, name: "A", block: "R1", exerciseNumber: 0, start: 10, duration: 30),
            Segment(kind: .work, name: "B", block: "R2", exerciseNumber: 0, start: 50, duration: 30),
        ])
        let d = TimelineDraft(t)
        #expect(d.items.map(\.name) == ["A", "B"])
        #expect(d.items.map(\.block) == ["R1", "R2"])
        #expect(d.usesDumbbells)
        #expect(d.timeline == t)
    }
}

@Suite("Tap-along")
struct TapAlongTests {
    @Test func exerciseAndRestTapsBecomeExercises() {
        var r = TapAlongRecorder()
        r.tap(.work, at: 15)
        r.tap(.rest, at: 55)
        r.tap(.work, at: 65)
        r.tap(.rest, at: 105)
        let items = r.items(endingAt: 200)
        #expect(items.map(\.start) == [15, 65])
        #expect(items.map(\.duration) == [40, 40])
        #expect(items.map(\.name) == ["Exercise 1", "Exercise 2"])
    }

    @Test func exerciseAfterExerciseStartsANewOne() {
        var r = TapAlongRecorder()
        r.tap(.work, at: 0)
        r.tap(.work, at: 30)
        let items = r.items(endingAt: 60)
        #expect(items.map(\.duration) == [30, 30])
    }

    @Test func anOpenExerciseEndsWhereRecordingStopped() {
        var r = TapAlongRecorder()
        r.tap(.work, at: 10)
        #expect(r.items(endingAt: 50).first?.duration == 40)
    }

    @Test func repeatedRestTapsAreIgnoredAndRestBeforeAnyExerciseToo() {
        var r = TapAlongRecorder()
        r.tap(.rest, at: 5)
        r.tap(.work, at: 10)
        r.tap(.rest, at: 20)
        r.tap(.rest, at: 25)
        #expect(r.items(endingAt: 60).map(\.duration) == [10])
    }

    @Test func seekingBackReRecordsFromThere() {
        var r = TapAlongRecorder()
        r.tap(.work, at: 10)
        r.tap(.rest, at: 50)
        r.tap(.work, at: 60)
        r.tap(.work, at: 30)          // went back to 30 s and tapped again
        let items = r.items(endingAt: 70)
        #expect(items.map(\.start) == [10, 30])
        #expect(items.map(\.duration) == [20, 40])
    }

    @Test func namesCanBeTypedAsYouGo() {
        var r = TapAlongRecorder()
        r.tap(.work, at: 0, name: "Squats")
        r.tap(.rest, at: 30)
        #expect(r.items(endingAt: 40).first?.name == "Squats")
    }

    @Test func undoRemovesTheLastTap() {
        var r = TapAlongRecorder()
        r.tap(.work, at: 0)
        r.tap(.rest, at: 30)
        r.undo()
        #expect(r.items(endingAt: 40).first?.duration == 40)
    }
}

@Suite("Gemini")
struct GeminiTests {
    @Test func requestAsksForJSONAboutTheVideo() throws {
        let req = try GeminiTimelineClient.request(videoID: "cbKkB3POqaY", apiKey: "KEY", model: "gemini-flash-latest")
        // Streamed, so the connection stays busy while Gemini watches (Google's advice for video).
        #expect(req.url?.absoluteString == "https://generativelanguage.googleapis.com/v1beta/models/gemini-flash-latest:streamGenerateContent?alt=sse")
        #expect(req.httpMethod == "POST")
        #expect(req.value(forHTTPHeaderField: "x-goog-api-key") == "KEY")
        #expect(req.url?.query == "alt=sse")                // the key never goes in the URL
        let body = try #require(req.httpBody.flatMap { try JSONSerialization.jsonObject(with: $0) as? [String: Any] })
        let parts = try #require((body["contents"] as? [[String: Any]])?.first?["parts"] as? [[String: Any]])
        let file = try #require(parts.compactMap { $0["file_data"] as? [String: Any] }.first)
        #expect(file["file_uri"] as? String == "https://www.youtube.com/watch?v=cbKkB3POqaY")
        let config = try #require(body["generationConfig"] as? [String: Any])
        #expect(config["responseMimeType"] as? String == "application/json")
        #expect(config["responseSchema"] != nil)
        // Faster and cheaper: low-resolution frames, one every 2 s (exercises last 30 s or more).
        #expect(config["mediaResolution"] as? String == "MEDIA_RESOLUTION_LOW")
        let video = try #require(parts.compactMap { $0["video_metadata"] as? [String: Any] }.first)
        #expect(video["fps"] as? Double == 0.5)
    }

    @Test func rejectsABadModelName() {
        #expect(throws: GeminiError.self) {
            try GeminiTimelineClient.request(videoID: "cbKkB3POqaY", apiKey: "K", model: "../evil?x=")
        }
    }

    @Test func turnsTheAnswerIntoADraft() throws {
        let inner = #"{"title":"HIIT","usesDumbbells":true,"exercises":[{"name":"Squats","block":"Round 1","start":15,"end":55},{"name":"Lunges","block":"Round 1","start":65,"end":105}]}"#
        let response = try JSONSerialization.data(withJSONObject: [
            "candidates": [["content": ["parts": [["text": inner]]]]],
        ])
        let draft = try GeminiTimelineClient.draft(from: response, videoID: "cbKkB3POqaY", videoLength: 1699, fallbackTitle: "x")
        #expect(draft.title == "HIIT")
        #expect(draft.usesDumbbells)
        #expect(draft.items.map(\.name) == ["Squats", "Lunges"])
        #expect(draft.items.map(\.duration) == [40, 40])
        #expect(draft.items.first?.block == "Round 1")
    }

    @Test func dropsNonsenseExercisesAndKeepsTheRest() throws {
        let inner = #"{"exercises":[{"name":"","start":0,"end":10},{"name":"Bad","start":50,"end":40},{"name":"Ok","start":10,"end":20}]}"#
        let response = try JSONSerialization.data(withJSONObject: ["candidates": [["content": ["parts": [["text": inner]]]]]])
        let draft = try GeminiTimelineClient.draft(from: response, videoID: "cbKkB3POqaY", videoLength: 100, fallbackTitle: "Fallback")
        #expect(draft.items.map(\.name) == ["Ok"])
        #expect(draft.title == "Fallback")
    }

    @Test func reportsAnAPIError() throws {
        let response = try JSONSerialization.data(withJSONObject: ["error": ["code": 400, "message": "API key not valid"]])
        #expect(throws: GeminiError.api("API key not valid")) {
            try GeminiTimelineClient.draft(from: response, videoID: "cbKkB3POqaY", videoLength: 100, fallbackTitle: "x")
        }
    }

    @Test func reportsAnUnreadableAnswer() throws {
        let response = try JSONSerialization.data(withJSONObject: ["candidates": [["content": ["parts": [["text": "not json"]]]]]])
        #expect(throws: GeminiError.unreadable) {
            try GeminiTimelineClient.draft(from: response, videoID: "cbKkB3POqaY", videoLength: 100, fallbackTitle: "x")
        }
    }

    @Test func picksTheNewestFlashModel() {
        let names = ["models/gemini-2.5-pro", "models/gemini-2.5-flash", "models/gemini-3-flash-preview",
                     "models/embedding-001", "models/gemini-2.0-flash"]
        #expect(GeminiTimelineClient.preferredModel(from: names) == "gemini-3-flash-preview")
        #expect(GeminiTimelineClient.preferredModel(from: []) == "gemini-flash-latest")
    }

    private static let busy = try! JSONSerialization.data(withJSONObject: ["error": [
        "code": 503, "status": "UNAVAILABLE",
        "message": "This model is currently experiencing high demand. Spikes in demand are usually temporary. Please try again later.",
    ]])
    private static let retired = try! JSONSerialization.data(withJSONObject: ["error": [
        "code": 404, "message": "This model models/gemini-2.5-flash is no longer available to new users.",
    ]])
    private static func overLimit(perDay: Bool, retryDelay: String = "20s") -> Data {
        try! JSONSerialization.data(withJSONObject: ["error": [
            "code": 429, "status": "RESOURCE_EXHAUSTED", "message": "You exceeded your current quota.",
            "details": [
                ["@type": "type.googleapis.com/google.rpc.QuotaFailure", "violations": [[
                    "quotaId": perDay ? "GenerateRequestsPerDayPerProjectPerModel-FreeTier"
                                      : "GenerateRequestsPerMinutePerProjectPerModel-FreeTier",
                ]]],
                ["@type": "type.googleapis.com/google.rpc.RetryInfo", "retryDelay": retryDelay],
            ],
        ]])
    }
    /// A streamed answer, cut into pieces the way Gemini sends it (one `data:` line per piece).
    private static func stream(_ inner: String, pieces: Int = 3) -> [String] {
        let size = max(1, inner.count / pieces + 1)
        var chunks: [String] = []
        var rest = Substring(inner)
        while !rest.isEmpty { chunks.append(String(rest.prefix(size))); rest = rest.dropFirst(size) }
        return chunks.map { chunk in
            let json = try! JSONSerialization.data(withJSONObject: ["candidates": [["content": ["parts": [["text": chunk]]]]]])
            return "data: " + String(decoding: json, as: UTF8.self)
        }
    }
    private static let okInner = #"{"blocks":[{"name":"Round 1","start":"0:15","workSeconds":40,"restSeconds":10,"exercises":["Squats","Lunges"]}]}"#
    private static func list(_ names: [String]) -> Data {
        try! JSONSerialization.data(withJSONObject: ["models": names.map {
            ["name": "models/\($0)", "supportedGenerationMethods": ["generateContent"]]
        }])
    }

    enum Reply { case ok, fail(Int, Data), lines([String]) }
    /// A background job: refused at creation (the model can't run one), or created and then
    /// answering each poll in turn.
    enum Job { case unsupported, createFails(Int, Data), runs([Poll]) }
    enum Poll { case running, done(String), failed(code: String, message: String), offline }

    /// A fake Gemini: the model list, background jobs, then one streamed reply per request;
    /// records the models asked, the waits, the polls and any cancel.
    private final class FakeGemini {
        var asked: [String] = []
        var jobsStarted: [String] = []
        var waits: [Double] = []
        var polls = 0
        var cancelled: [String] = []
        var createBodies: [[String: Any]] = []
        let models: [String]
        let reply: (String, Int) -> Reply      // model, how many times it has been asked (1 = first)
        let job: (String, Int) -> Job
        private var running: [Poll] = []
        init(models: [String], reply: @escaping (String, Int) -> Reply = { _, _ in .ok },
             job: @escaping (String, Int) -> Job = { _, _ in .unsupported }) {
            self.models = models; self.reply = reply; self.job = job
        }

        func send(_ req: URLRequest) async throws -> (status: Int, lines: AsyncThrowingStream<String, Error>) {
            #expect(req.value(forHTTPHeaderField: "x-goog-api-key") == "K")
            #expect(req.url?.query?.contains("K") != true)
            let url = req.url!.absoluteString
            let path = req.url!.lastPathComponent
            if url.hasSuffix("/interactions") {
                let body = try JSONSerialization.jsonObject(with: req.httpBody!) as! [String: Any]
                createBodies.append(body)
                let model = body["model"] as! String
                jobsStarted.append(model)
                switch job(model, jobsStarted.filter { $0 == model }.count) {
                case .unsupported:
                    let bad = Self.json(["error": ["code": 400, "message": "Background mode is not supported for this model."]])
                    return (400, Self.lines([bad]))
                case .createFails(let status, let data): return (status, Self.lines([String(decoding: data, as: UTF8.self)]))
                case .runs(let polls):
                    running = polls
                    return (200, Self.lines([Self.json(["id": "job-\(jobsStarted.count)", "status": "in_progress"])]))
                }
            }
            if url.hasSuffix("/cancel") {
                cancelled.append(req.url!.deletingLastPathComponent().lastPathComponent)
                return (200, Self.lines(["{}"]))
            }
            if url.contains("/interactions/") {
                polls += 1
                let poll = running.isEmpty ? .running : running.removeFirst()
                switch poll {
                case .offline: throw URLError(.networkConnectionLost)
                case .running: return (200, Self.lines([Self.json(["id": path, "status": "in_progress"])]))
                case .done(let text):
                    return (200, Self.lines([Self.json(["id": path, "status": "completed", "steps": [
                        ["type": "thought", "summary": [["type": "text", "text": "Looking"]]],
                        ["type": "model_output", "content": [["type": "text", "text": text]]],
                    ]])]))
                case .failed(let code, let message):
                    return (200, Self.lines([Self.json(["id": path, "status": "failed",
                                                        "errors": [["code": code, "message": message]]])]))
                }
            }
            if path == "models" { return (200, Self.lines([String(decoding: GeminiTests.list(models), as: UTF8.self)])) }
            let model = path.replacingOccurrences(of: ":streamGenerateContent", with: "")
            asked.append(model)
            switch reply(model, asked.filter { $0 == model }.count) {
            case .ok: return (200, Self.lines(GeminiTests.stream(GeminiTests.okInner)))
            case .lines(let l): return (200, Self.lines(l))
            case .fail(let status, let body): return (status, Self.lines([String(decoding: body, as: UTF8.self)]))
            }
        }
        func sleep(_ seconds: Double) async throws {
            waits.append(seconds)
            try await Task.sleep(for: .milliseconds(2))      // real time passes, so a cancel can land
        }
        static func json(_ o: [String: Any]) -> String {
            String(decoding: try! JSONSerialization.data(withJSONObject: o), as: UTF8.self)
        }
        static func lines(_ l: [String]) -> AsyncThrowingStream<String, Error> {
            AsyncThrowingStream { c in l.forEach { c.yield($0) }; c.finish() }
        }
    }

    private func fetch(_ fake: FakeGemini, model: String = "gemini-3-flash-preview", videoLength: Double = 200,
                       onProgress: @MainActor (GeminiProgress) -> Void = { _ in }) async throws -> TimelineDraft {
        try await GeminiTimelineClient.fetchDraft(videoID: "cbKkB3POqaY", apiKey: "K", model: model, videoLength: videoLength,
                                                  fallbackTitle: "x", send: fake.send, sleep: fake.sleep,
                                                  onProgress: onProgress)
    }

    // MARK: Background jobs: Google keeps working even if the phone drops the connection.

    @Test func runsAsABackgroundJobOnGooglesSide() async throws {
        let fake = FakeGemini(models: [], job: { _, _ in .runs([.running, .running, .done(Self.okInner)]) })
        var events: [GeminiProgress] = []
        let draft = try await fetch(fake) { events.append($0) }
        #expect(draft.items.map(\.name) == ["Squats", "Lunges"])
        #expect(fake.jobsStarted == ["gemini-3-flash-preview"])
        #expect(fake.asked.isEmpty)                            // no streamed request needed
        #expect(fake.polls == 3)
        #expect(fake.waits == [5, 5, 5])                       // a poll every 5 s
        #expect(events.contains(.onGooglesSide))
    }

    @Test func theBackgroundJobAsksForTheVideoAndAJSONPlan() async throws {
        let fake = FakeGemini(models: [], job: { _, _ in .runs([.done(Self.okInner)]) })
        _ = try await fetch(fake)
        let body = try #require(fake.createBodies.first)
        #expect(body["background"] as? Bool == true)
        #expect(body["model"] as? String == "gemini-3-flash-preview")
        let input = try #require(body["input"] as? [[String: Any]])
        let video = try #require(input.first { $0["type"] as? String == "video" })
        #expect(video["uri"] as? String == "https://www.youtube.com/watch?v=cbKkB3POqaY")
        #expect(video["resolution"] as? String == "low")
        let processing = try #require(video["processing"] as? [String: Any])
        #expect(processing["type"] as? String == "static")
        #expect(processing["fps"] as? Double == 0.5)
        #expect(input.contains { $0["type"] as? String == "text" })
        let format = try #require(body["response_format"] as? [String: Any])
        #expect(format["type"] as? String == "text")
        #expect(format["mime_type"] as? String == "application/json")
        #expect((format["schema"] as? [String: Any])?["type"] as? String == "object")
    }

    @Test func ifTwoClipsOfOneVideoAreRefusedTheWholeVideoIsSent() async throws {
        let fake = FakeGemini(models: [], job: { _, n in n == 1 ? .unsupported : .runs([.done(Self.okInner)]) })
        let draft = try await fetch(fake, videoLength: 1699)
        #expect(draft.items.count == 2)
        func videos(_ body: [String: Any]) -> Int {
            (body["input"] as? [[String: Any]] ?? []).filter { $0["type"] as? String == "video" }.count
        }
        #expect(fake.createBodies.map(videos) == [2, 1])
        #expect(fake.asked.isEmpty)
    }

    @Test func aRefusedSplitIsntTriedAgainForThatModel() async throws {
        let fake = FakeGemini(models: [], job: { _, n in
            switch n {
            case 1: .unsupported                                                   // the two clips
            case 2: .runs([.failed(code: "UNAVAILABLE", message: "Overloaded.")])  // whole video, busy
            default: .runs([.done(Self.okInner)])
            }
        })
        _ = try await fetch(fake, videoLength: 1699)
        func videos(_ body: [String: Any]) -> Int {
            (body["input"] as? [[String: Any]] ?? []).filter { $0["type"] as? String == "video" }.count
        }
        #expect(fake.createBodies.map(videos) == [2, 1, 1])
    }

    private func videoCounts(_ fake: FakeGemini) -> [Int] {
        fake.createBodies.map { ($0["input"] as? [[String: Any]] ?? []).filter { $0["type"] as? String == "video" }.count }
    }

    @Test func aTwoClipJobThatFailsWhileRunningIsTriedWithTheWholeVideo() async throws {
        let fake = FakeGemini(models: [], job: { _, n in
            n == 1 ? .runs([.failed(code: "INVALID_ARGUMENT", message: "Clipping isn't supported for this video.")])
                   : .runs([.done(Self.okInner)])
        })
        let draft = try await fetch(fake, videoLength: 1699)
        #expect(draft.items.map(\.name) == ["Squats", "Lunges"])
        #expect(videoCounts(fake) == [2, 1])
    }

    @Test func aTwoClipJobThatFindsNothingIsTriedWithTheWholeVideo() async throws {
        let fake = FakeGemini(models: [], job: { _, n in
            n == 1 ? .runs([.done(#"{"title":"x","blocks":[]}"#)]) : .runs([.done(Self.okInner)])
        })
        let draft = try await fetch(fake, videoLength: 1699)
        #expect(draft.items.count == 2)
        #expect(videoCounts(fake) == [2, 1])
    }

    @Test func anUnreadableAnswerOnTheLastTrySaysSo() async throws {
        // Busy until the last attempt, which sends two clips and gets back nonsense.
        var count = 0
        let fake = FakeGemini(models: [], job: { _, _ in
            count += 1
            return count < GeminiTimelineClient.maxAttempts
                ? .runs([.failed(code: "UNAVAILABLE", message: "Overloaded.")])
                : .runs([.done("not json")])
        })
        await #expect(throws: GeminiError.unreadable) { try await fetch(fake, videoLength: 1699) }
    }

    @Test func aWholeVideoJobThatFindsNothingIsAnswerEnough() async throws {
        let fake = FakeGemini(models: [], job: { _, _ in .runs([.done(#"{"blocks":[]}"#)]) })
        let draft = try await fetch(fake, videoLength: 200)
        #expect(draft.items.isEmpty)
        #expect(fake.jobsStarted.count == 1)
    }

    @Test func aModelThatCantRunAJobAtAllIsStreamedAfterBothTries() async throws {
        let fake = FakeGemini(models: [], job: { _, _ in .unsupported })
        _ = try await fetch(fake, videoLength: 1699)
        #expect(fake.jobsStarted.count == 2)
        #expect(fake.asked == ["gemini-3-flash-preview"])
    }

    @Test func aDroppedConnectionWhilePollingDoesntLoseTheJob() async throws {
        let fake = FakeGemini(models: [], job: { _, _ in .runs([.running, .offline, .offline, .done(Self.okInner)]) })
        let draft = try await fetch(fake)
        #expect(draft.items.count == 2)
        #expect(fake.jobsStarted.count == 1)                   // the same job, not a new one
    }

    @Test func aModelThatCantRunInTheBackgroundIsStreamedInstead() async throws {
        let fake = FakeGemini(models: [], job: { _, _ in .unsupported })
        _ = try await fetch(fake)
        #expect(fake.jobsStarted == ["gemini-3-flash-preview"])
        #expect(fake.asked == ["gemini-3-flash-preview"])
    }

    @Test func aJobThatFailsBecauseGoogleIsBusyIsStartedAgainAfterAWait() async throws {
        let fake = FakeGemini(models: [], job: { _, n in
            n == 1 ? .runs([.failed(code: "UNAVAILABLE", message: "The model is overloaded.")]) : .runs([.done(Self.okInner)])
        })
        _ = try await fetch(fake)
        #expect(fake.jobsStarted == ["gemini-3-flash-preview", "gemini-3-flash-preview"])
        #expect(fake.waits == [5, 5, 5])                        // poll, the busy wait, poll
    }

    @Test func aJobOverTheLimitMovesToAnotherModel() async throws {
        let fake = FakeGemini(models: ["gemini-3-flash-preview", "gemini-3.5-flash-lite"], job: { m, _ in
            m == "gemini-3-flash-preview"
                ? .createFails(429, Self.overLimit(perDay: true))
                : .runs([.done(Self.okInner)])
        })
        _ = try await fetch(fake)
        #expect(fake.jobsStarted == ["gemini-3-flash-preview", "gemini-3.5-flash-lite"])
    }

    @Test func aJobThatFailsForAnotherReasonSaysWhy() async {
        let fake = FakeGemini(models: [], job: { _, _ in .runs([.failed(code: "INVALID_ARGUMENT", message: "Video is private.")]) })
        await #expect(throws: GeminiError.api("Video is private.")) { try await fetch(fake) }
    }

    @Test func cancellingStopsTheJobOnGooglesSide() async throws {
        let fake = FakeGemini(models: [], job: { _, _ in .runs([]) })      // never finishes
        let task = Task { try await fetch(fake) }
        try await Task.sleep(for: .milliseconds(50))
        task.cancel()
        _ = await task.result
        try await Task.sleep(for: .milliseconds(50))               // the cancel is sent on its own
        #expect(fake.cancelled == ["job-1"])
    }

    @Test func readsAStreamedAnswerAndCountsExercisesAsTheyArrive() async throws {
        let fake = FakeGemini(models: []) { _, _ in .ok }
        var found: [Int] = []
        let draft = try await fetch(fake) { if case .found(let n) = $0 { found.append(n) } }
        #expect(draft.items.map(\.name) == ["Squats", "Lunges"])
        #expect(found.last == 2)
        #expect(found == found.sorted())
    }

    @Test func busyMeansWaitAndAskTheSameModelAgain() async throws {
        let fake = FakeGemini(models: ["gemini-3.5-flash-lite"]) { _, n in n == 1 ? .fail(503, Self.busy) : .ok }
        var events: [GeminiProgress] = []
        _ = try await fetch(fake) { events.append($0) }
        #expect(fake.asked == ["gemini-3-flash-preview", "gemini-3-flash-preview"])
        #expect(fake.waits == [5])
        #expect(events.contains(.waiting(seconds: 5)))
    }

    @Test func aModelThatStaysBusyGivesWayToTheNextOne() async throws {
        let fake = FakeGemini(models: ["gemini-2.0-flash", "gemini-3.5-flash-lite", "gemini-3-flash-preview", "gemini-2.5-pro"]) { m, _ in
            m == "gemini-3-flash-preview" ? .fail(503, Self.busy) : .ok
        }
        let draft = try await fetch(fake)
        #expect(draft.items.count == 2)
        // Two waits on the chosen model, then the best other flash model the key can use; never pro.
        #expect(fake.asked == ["gemini-3-flash-preview", "gemini-3-flash-preview", "gemini-3-flash-preview", "gemini-3.5-flash-lite"])
        #expect(fake.waits == [5, 15])
    }

    @Test func aBusyMessageHalfwayThroughTheStreamCountsAsBusy() async throws {
        let midway = ["data: " + String(decoding: Self.busy, as: UTF8.self)]
        let fake = FakeGemini(models: []) { _, n in n == 1 ? .lines(midway) : .ok }
        _ = try await fetch(fake)
        #expect(fake.asked.count == 2 && fake.waits == [5])
    }

    @Test func overTheMinuteLimitWaitsAsLongAsGoogleSays() async throws {
        let fake = FakeGemini(models: []) { _, n in n == 1 ? .fail(429, Self.overLimit(perDay: false, retryDelay: "21s")) : .ok }
        _ = try await fetch(fake)
        #expect(fake.asked == ["gemini-3-flash-preview", "gemini-3-flash-preview"])
        #expect(fake.waits == [21])
    }

    @Test func dailyLimitUsedUpMovesStraightToAnotherModel() async throws {
        let fake = FakeGemini(models: ["gemini-3-flash-preview", "gemini-3.5-flash-lite"]) { m, _ in
            m == "gemini-3-flash-preview" ? .fail(429, Self.overLimit(perDay: true, retryDelay: "3600s")) : .ok
        }
        _ = try await fetch(fake)
        #expect(fake.asked == ["gemini-3-flash-preview", "gemini-3.5-flash-lite"])
        #expect(fake.waits.isEmpty)
    }

    @Test func skipsARetiredModel() async throws {
        let fake = FakeGemini(models: ["gemini-2.5-flash", "gemini-3.5-flash-lite"]) { m, _ in
            m == "gemini-2.5-flash" ? .fail(404, Self.retired) : .ok
        }
        _ = try await fetch(fake, model: "gemini-2.5-flash")
        #expect(fake.asked == ["gemini-2.5-flash", "gemini-3.5-flash-lite"])
        #expect(fake.waits.isEmpty)
    }

    @Test func otherErrorsDontTryAgain() async {
        let bad = try! JSONSerialization.data(withJSONObject: ["error": ["code": 400, "message": "API key not valid."]])
        let fake = FakeGemini(models: ["gemini-3.5-flash-lite"]) { _, _ in .fail(400, bad) }
        await #expect(throws: GeminiError.api("API key not valid.")) { try await fetch(fake) }
        #expect(fake.asked.count == 1)
    }

    @Test func aRealErrorOnTheLastRequestIsShownAsItIs() async {
        let bad = try! JSONSerialization.data(withJSONObject: ["error": ["code": 400, "message": "API key expired."]])
        var count = 0
        let lastBad = FakeGemini(models: ["gemini-3.5-flash-lite"]) { _, _ in
            count += 1
            return count == GeminiTimelineClient.maxAttempts ? .fail(400, bad) : .fail(503, Self.busy)
        }
        await #expect(throws: GeminiError.api("API key expired.")) { try await fetch(lastBad) }
        #expect(lastBad.asked.count == GeminiTimelineClient.maxAttempts)
    }

    @Test func givesUpAfterAFewRequestsWhenEverythingIsBusy() async {
        let fake = FakeGemini(models: ["gemini-3-flash-preview", "gemini-3.5-flash-lite", "gemini-flash-latest"]) { _, _ in .fail(503, Self.busy) }
        await #expect(throws: GeminiError.busy) { try await fetch(fake) }
        #expect(fake.asked.count == GeminiTimelineClient.maxAttempts)
    }

    @Test func decidesWhatToDoAfterAFailure() {
        typealias C = GeminiTimelineClient
        #expect(C.retry(status: 503, body: Self.busy, retriesSoFar: 0) == .sameModel(after: 5))
        #expect(C.retry(status: 500, body: Data(), retriesSoFar: 1) == .sameModel(after: 15))
        #expect(C.retry(status: 503, body: Self.busy, retriesSoFar: 2) == .anotherModel)
        #expect(C.retry(status: 429, body: Self.overLimit(perDay: false, retryDelay: "33.5s"), retriesSoFar: 0) == .sameModel(after: 33.5))
        #expect(C.retry(status: 429, body: Self.overLimit(perDay: false, retryDelay: "300s"), retriesSoFar: 0) == .anotherModel)
        #expect(C.retry(status: 429, body: Self.overLimit(perDay: true), retriesSoFar: 0) == .anotherModel)
        #expect(C.retry(status: 429, body: Data(), retriesSoFar: 0) == .sameModel(after: 20))
        #expect(C.retry(status: 404, body: Self.retired, retriesSoFar: 0) == .anotherModel)
        #expect(C.retry(status: 400, body: Data(), retriesSoFar: 0) == .giveUp)
    }

    @Test func theWaitingCardSaysWhatIsHappening() {
        let now = Date(timeIntervalSince1970: 1000)
        var s = GeminiWaitStatus()
        s.apply(.asking(model: "gemini-3.5-flash-lite"), now: now)
        #expect(s.model == "gemini-3.5-flash-lite")
        #expect(s.line(now: now) == nil)
        s.apply(.found(1), now: now)
        #expect(s.line(now: now) == "Found 1 exercise so far")
        s.apply(.found(12), now: now)
        #expect(s.line(now: now) == "Found 12 exercises so far")
        s.apply(.waiting(seconds: 15), now: now)
        #expect(s.line(now: now.addingTimeInterval(3)) == "Gemini is busy. Trying again in 12 s")
        s.apply(.asking(model: "gemini-3.8-flash"), now: now)
        #expect(s.line(now: now) == nil)           // a fresh request starts from nothing
        s.apply(.onGooglesSide, now: now)
        #expect(s.line(now: now) == "Running on Google's side: it carries on if the phone locks")
        #expect(s.model == "gemini-3.8-flash")
    }
}

@Suite("Typing times")
struct ClockParseTests {
    @Test func readsMinutesSecondsAndPlainSeconds() {
        #expect(Double(clock: "1:05") == 65)
        #expect(Double(clock: "34:33") == 2073)
        #expect(Double(clock: "1:02:03") == 3723)
        #expect(Double(clock: "45") == 45)
        #expect(Double(clock: " 0:15 ") == 15)
    }

    @Test func rejectsNonsense() {
        #expect(Double(clock: "") == nil)
        #expect(Double(clock: "1:75") == nil)
        #expect(Double(clock: "a:10") == nil)
        #expect(Double(clock: "-5") == nil)
    }

    @Test func roundTripsWithClockString() {
        #expect(Double(clock: 125.0.clockString) == 125)
    }
}
