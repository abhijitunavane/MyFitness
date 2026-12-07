import Foundation
import Testing
@testable import MyFitness

/// Gemini describes a video as blocks (one rhythm of work and rest each); the app works out every
/// exercise's start and end from them, so one misread second can't drift the whole plan.
@Suite("Gemini blocks")
struct GeminiBlocksTests {
    private func block(_ name: String, start: Double? = nil, breakBefore: Double? = nil,
                       work: Double, rest: Double, _ exercises: [String]) -> PlanBlock {
        PlanBlock(name: name, start: start, breakBefore: breakBefore, work: work, rest: rest, exercises: exercises)
    }

    @Test func laysOutABlockAsWorkThenRest() {
        let items = PlanBlock.layout([block("Round 1", start: 15, work: 40, rest: 10, ["A", "B", "C"])])
        #expect(items.map(\.name) == ["A", "B", "C"])
        #expect(items.map(\.start) == [15, 65, 115])
        #expect(items.map(\.duration) == [40, 40, 40])
        #expect(items.allSatisfy { $0.block == "Round 1" })
    }

    @Test func aBlockWithoutAStartFollowsTheOneBeforeAfterItsBreak() {
        let items = PlanBlock.layout([
            block("Round 1", start: 15, work: 40, rest: 10, ["A", "B"]),          // ends at 105
            block("Round 2", breakBefore: 15, work: 30, rest: 10, ["C", "D"]),
        ])
        #expect(items.map(\.start) == [15, 65, 120, 160])
        #expect(items.map(\.duration) == [40, 40, 30, 30])
        #expect(items.map(\.block) == ["Round 1", "Round 1", "Round 2", "Round 2"])
    }

    @Test func withNoBreakGivenTheUsualRestIsUsed() {
        let items = PlanBlock.layout([
            block("Round 1", start: 0, work: 40, rest: 10, ["A"]),                 // ends at 40
            block("Round 2", work: 30, rest: 20, ["B"]),
        ])
        #expect(items.map(\.start) == [0, 50])
    }

    @Test func setsWithNoRestInsideAndALongBreakBetween() {
        // Like Chloe Ting's videos: exercises run straight on within a set, 30 s rest between sets.
        let items = PlanBlock.layout([
            block("Set 1", start: 20, work: 30, rest: 0, ["A", "B", "C"]),         // ends at 110
            block("Set 2", breakBefore: 30, work: 30, rest: 0, ["A", "B", "C"]),
        ])
        #expect(items.map(\.start) == [20, 50, 80, 140, 170, 200])
    }

    @Test func theCoolDownKeepsItsOwnRhythm() {
        let items = PlanBlock.layout([
            block("Workout", start: 15, work: 50, rest: 10, ["A", "B"]),           // ends at 125
            block("Cool-down", start: 145, work: 30, rest: 10, ["Stretch R", "Stretch L"]),
        ])
        #expect(items.map(\.start) == [15, 75, 145, 185])
        #expect(items.map(\.duration) == [50, 50, 30, 30])
    }

    @Test func aStartThatWouldOverlapTheBlockBeforeIsIgnored() {
        let items = PlanBlock.layout([
            block("Round 1", start: 15, work: 40, rest: 10, ["A", "B"]),           // ends at 105
            block("Round 2", start: 90, breakBefore: 15, work: 30, rest: 10, ["C"]),
        ])
        #expect(items.map(\.start) == [15, 65, 120])
    }

    @Test func dropsBlocksAndNamesThatMakeNoSense() {
        let items = PlanBlock.layout([
            block("Broken", start: 0, work: 0, rest: 10, ["X"]),
            block(" ", start: 10, work: 20, rest: -5, ["  A ", "", "B"]),
        ])
        #expect(items.map(\.name) == ["A", "B"])
        #expect(items.map(\.start) == [10, 30])                                // a negative rest counts as none
        #expect(items.allSatisfy { $0.block == "Workout" })
    }

    // MARK: Reading Gemini's answer

    private func answer(_ inner: String, videoLength: Double = 1699) throws -> TimelineDraft {
        try GeminiTimelineClient.draft(fromText: inner, videoID: "cbKkB3POqaY", videoLength: videoLength, fallbackTitle: "x")
    }

    @Test func readsBlocksWithClockStarts() throws {
        let draft = try answer(#"""
        {"title":"HIIT","usesDumbbells":false,"blocks":[
          {"name":"Round 1","start":"0:15","workSeconds":40,"restSeconds":10,"exercises":["Standing Jacks","Squats"]},
          {"name":"Round 2","start":"15:20","workSeconds":30,"restSeconds":10,"exercises":["Crunches"]},
          {"name":"Cool-down","breakBeforeSeconds":15,"workSeconds":30,"restSeconds":10,"exercises":["Child's Pose"]}
        ]}
        """#)
        #expect(draft.title == "HIIT")
        #expect(draft.items.map(\.start) == [15, 65, 920, 965])
        #expect(draft.items.map(\.block) == ["Round 1", "Round 1", "Round 2", "Cool-down"])
    }

    @Test func anUnreadableStartFallsBackToTheBreak() throws {
        let draft = try answer(#"""
        {"blocks":[
          {"name":"Round 1","start":"0:15","workSeconds":40,"restSeconds":10,"exercises":["A"]},
          {"name":"Round 2","start":"soon","breakBeforeSeconds":20,"workSeconds":40,"restSeconds":10,"exercises":["B"]}
        ]}
        """#)
        #expect(draft.items.map(\.start) == [15, 75])
    }

    @Test func aPlanLongerThanTheVideoIsFlaggedNotCut() throws {
        // The fit check: the editor shows the problem, so the owner sees the timings are off.
        let draft = try answer(#"""
        {"blocks":[{"name":"Round 1","start":"0:15","workSeconds":40,"restSeconds":10,"exercises":["A","B","C"]}]}
        """#, videoLength: 130)
        #expect(draft.items.count == 3)
        #expect(draft.problems.contains(.pastTheEnd(3)))
    }

    @Test func stillReadsTheOlderListOfExercises() throws {
        let draft = try answer(#"{"exercises":[{"name":"Squats","block":"Round 1","start":15,"end":55}]}"#)
        #expect(draft.items.map(\.name) == ["Squats"])
        #expect(draft.items.first?.duration == 40)
    }

    @Test func thePromptAndSchemaAskForBlocks() throws {
        let props = try #require(GeminiTimelineClient.jsonSchema["properties"] as? [String: Any])
        let blocks = try #require(props["blocks"] as? [String: Any])
        let item = try #require((blocks["items"] as? [String: Any])?["properties"] as? [String: Any])
        #expect(Set(item.keys) == ["name", "start", "breakBeforeSeconds", "workSeconds", "restSeconds", "exercises"])
        let streamProps = try #require(GeminiTimelineClient.schema["properties"] as? [String: Any])
        #expect(streamProps["blocks"] != nil)
        #expect(GeminiTimelineClient.prompt.contains("M:SS"))
    }

    // MARK: Which frames Gemini sees

    @Test func aLongVideoIsSentAsASharpStartAndALightRest() throws {
        let req = try GeminiTimelineClient.interactionRequest(videoID: "cbKkB3POqaY", apiKey: "K", model: "gemini-flash-latest",
                                                              videoLength: 1699)
        let body = try #require(req.httpBody.flatMap { try JSONSerialization.jsonObject(with: $0) as? [String: Any] })
        let videos = try #require(body["input"] as? [[String: Any]]).filter { $0["type"] as? String == "video" }
        #expect(videos.count == 2)
        // The first 3 minutes every second at high resolution: that's where the rhythm is read.
        #expect(videos[0]["resolution"] as? String == "high")
        let first = try #require(videos[0]["processing"] as? [String: Any])
        #expect(first["start_offset"] as? String == "0s")
        #expect(first["end_offset"] as? String == "180s")
        #expect(first["fps"] as? Double == 1)
        // The rest at low resolution, a frame every 2 s: enough for names and block changes.
        #expect(videos[1]["resolution"] as? String == "low")
        let rest = try #require(videos[1]["processing"] as? [String: Any])
        #expect(rest["start_offset"] as? String == "180s")
        #expect(rest["end_offset"] == nil)
        #expect(rest["fps"] as? Double == 0.5)
        // Between the clips: the second one continues the video, so times count from 0:00.
        let input = try #require(body["input"] as? [[String: Any]])
        let between = try #require(input.firstIndex { $0["start_offset"] == nil && $0["type"] as? String == "text" })
        #expect(between == 1)
        #expect((input[1]["text"] as? String)?.contains("3:00") == true)
    }

    @Test func aShortOrUnknownVideoIsSentWhole() throws {
        for length in [0.0, 200] {
            let req = try GeminiTimelineClient.interactionRequest(videoID: "cbKkB3POqaY", apiKey: "K",
                                                                  model: "gemini-flash-latest", videoLength: length)
            let body = try #require(req.httpBody.flatMap { try JSONSerialization.jsonObject(with: $0) as? [String: Any] })
            let videos = try #require(body["input"] as? [[String: Any]]).filter { $0["type"] as? String == "video" }
            #expect(videos.count == 1)
            #expect(videos[0]["resolution"] as? String == "low")
        }
    }

    @Test func aRefusedTwoClipRequestIsSentAgainAsOneVideo() throws {
        let split = try GeminiTimelineClient.interactionRequest(videoID: "cbKkB3POqaY", apiKey: "K", model: "gemini-flash-latest",
                                                                videoLength: 1699, split: false)
        let body = try #require(split.httpBody.flatMap { try JSONSerialization.jsonObject(with: $0) as? [String: Any] })
        #expect(try #require(body["input"] as? [[String: Any]]).filter { $0["type"] as? String == "video" }.count == 1)
    }

    @Test func countsExerciseNamesAsTheyStreamIn() {
        typealias C = GeminiTimelineClient
        #expect(C.exercisesSoFar(in: #"{"blocks":[{"name":"Round 1","exercises":["A","B"#) == 2)
        #expect(C.exercisesSoFar(in: #"{"blocks":[{"name":"R1","exercises":["A","B"]},{"name":"R2","exercises":["C"]}]}"#) == 3)
        #expect(C.exercisesSoFar(in: #"{"blocks":[{"name":"Round 1""#) == 0)
    }

    // MARK: Which model

    @Test func prefersFullFlashForAccuracyThenLite() {
        let names = ["gemini-3.8-flash", "gemini-3.1-flash-lite", "gemini-3.5-flash-lite", "gemini-flash-lite-latest",
                     "gemini-3.6-flash", "gemini-3.8-flash-tts"]
        #expect(GeminiTimelineClient.rankedModels(from: names) ==
                ["gemini-3.8-flash", "gemini-3.5-flash-lite", "gemini-3.1-flash-lite", "gemini-flash-lite-latest", "gemini-3.6-flash"])
        // An older full Flash likely has the same small daily allowance, so Lite goes before it.
        #expect(GeminiTimelineClient.defaultModel == "gemini-flash-latest")
        #expect(GeminiTimelineClient.fallbackModels == ["gemini-flash-latest", "gemini-flash-lite-latest"])
    }
}
