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
        #expect(req.url?.absoluteString == "https://generativelanguage.googleapis.com/v1beta/models/gemini-flash-latest:generateContent")
        #expect(req.httpMethod == "POST")
        #expect(req.value(forHTTPHeaderField: "x-goog-api-key") == "KEY")
        #expect(req.url?.query == nil)                      // the key never goes in the URL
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
    private static let ok = try! JSONSerialization.data(withJSONObject: ["candidates": [["content": ["parts": [[
        "text": #"{"exercises":[{"name":"Squats","start":15,"end":55}]}"#,
    ]]]]]])
    private static func list(_ names: [String]) -> Data {
        try! JSONSerialization.data(withJSONObject: ["models": names.map {
            ["name": "models/\($0)", "supportedGenerationMethods": ["generateContent"]]
        }])
    }

    /// A fake Gemini: the model list, then one answer per model asked.
    private final class FakeGemini {
        var asked: [String] = []
        let models: [String]
        let answer: (String) -> (Data, Int)
        init(models: [String], answer: @escaping (String) -> (Data, Int)) { self.models = models; self.answer = answer }

        func send(_ req: URLRequest) async throws -> (Data, Int) {
            let path = req.url!.lastPathComponent
            if path == "models" { return (GeminiTests.list(models), 200) }
            let model = path.replacingOccurrences(of: ":generateContent", with: "")
            asked.append(model)
            return answer(model)
        }
    }

    private func fetch(_ fake: FakeGemini, model: String = "gemini-3-flash-preview") async throws -> TimelineDraft {
        try await GeminiTimelineClient.fetchDraft(videoID: "cbKkB3POqaY", apiKey: "K", model: model, videoLength: 100,
                                                  fallbackTitle: "x", send: fake.send)
    }

    @Test func triesTheKeysOtherModelsWhenGeminiIsBusy() async throws {
        let fake = FakeGemini(models: ["gemini-2.0-flash", "gemini-3.5-flash-lite", "gemini-3-flash-preview", "gemini-2.5-pro"]) {
            $0 == "gemini-3-flash-preview" ? (Self.busy, 503) : (Self.ok, 200)
        }
        let draft = try await fetch(fake)
        #expect(draft.items.map(\.name) == ["Squats"])
        // The newest other flash model the key can use, a lite one included; never a pro model.
        #expect(fake.asked == ["gemini-3-flash-preview", "gemini-3.5-flash-lite"])
    }

    @Test func skipsARetiredModel() async throws {
        let fake = FakeGemini(models: ["gemini-2.5-flash", "gemini-3.5-flash-lite"]) {
            $0 == "gemini-2.5-flash" ? (Self.retired, 404) : (Self.ok, 200)
        }
        _ = try await fetch(fake, model: "gemini-2.5-flash")
        #expect(fake.asked == ["gemini-2.5-flash", "gemini-3.5-flash-lite"])
    }

    @Test func otherErrorsDontTryAgain() async {
        let bad = try! JSONSerialization.data(withJSONObject: ["error": ["code": 400, "message": "API key not valid."]])
        let fake = FakeGemini(models: ["gemini-3.5-flash-lite"]) { _ in (bad, 400) }
        await #expect(throws: GeminiError.api("API key not valid.")) { try await fetch(fake) }
        #expect(fake.asked.count == 1)
    }

    @Test func saysSoWhenEveryModelIsBusy() async {
        let fake = FakeGemini(models: ["gemini-3-flash-preview", "gemini-3.5-flash-lite", "gemini-flash-latest"]) { _ in (Self.busy, 503) }
        await #expect(throws: GeminiError.busy) { try await fetch(fake) }
        #expect(fake.asked.count == 3 && Set(fake.asked).count == 3)       // each model once
    }

    @Test func busyMeansOverloadedOrOverTheModelsLimit() {
        #expect(GeminiTimelineClient.shouldTryAnother(status: 503, data: Self.busy))
        #expect(GeminiTimelineClient.shouldTryAnother(status: 429, data: Data()))     // each model has its own free limit
        #expect(GeminiTimelineClient.shouldTryAnother(status: 404, data: Self.retired))
        #expect(!GeminiTimelineClient.shouldTryAnother(status: 400, data: Data()))
        #expect(!GeminiTimelineClient.shouldTryAnother(status: 200, data: Self.ok))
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
