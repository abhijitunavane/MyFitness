import Foundation
import Testing

/// Locates this test bundle (the timeline JSONs from Shared/ are copied into it).
private final class BundleToken {}
private let testBundle = Bundle(for: BundleToken.self)

private func load(_ id: String) throws -> WorkoutTimeline {
    try #require(WorkoutTimeline.bundled(id, bundle: testBundle), "missing \(id).json")
}

@Suite("Bundled timelines")
struct BundledTimelineTests {
    @Test func dumbbellVideoHas36Exercises() throws {
        let t = try load("WxAkMuXERBE")
        #expect(t.exerciseCount == 36)
        #expect(t.segments.count == 71)             // 36 exercises + 35 rests
        #expect(t.segments.first?.start == 15)     // measured against the video's own counter
        #expect(t.segments.last?.end == 2055)
        #expect(t.segments.last!.end <= t.videoLength)
    }

    @Test func bodyweightVideoMatchesTheVideosRoundBreaks() throws {
        // Measured against the video's own counter: starts at 15 s, 5 s extra before round 2 and the cool-down.
        let t = try load("cbKkB3POqaY")
        #expect(t.exerciseCount == 37)
        let firstOf = { (block: String) in t.segments.first { $0.block == block }?.start }
        #expect(firstOf("Round 1") == 15)
        #expect(firstOf("Round 2") == 920)
        #expect(firstOf("Cool-down") == 1525)
        #expect(t.segments.last?.end == 1675)
        #expect(t.segments.last!.end <= t.videoLength)
    }

    @Test func fullBodyDumbbellVideoIsBundled() throws {
        // Caroline Girvan's 20 min no-repeat full body: 19 exercises at 40/20 from 1:14, then the 1-minute Maker.
        #expect(WorkoutTimeline.bundledIDs.contains("l9_SoClAO5g"))
        let t = try load("l9_SoClAO5g")
        #expect(t.usesDumbbells)
        #expect(t.exerciseCount == 20)
        let works = t.segments.filter { $0.kind == .work }
        #expect(works.first?.start == 74)
        #expect(works.first?.name == "Chest Press")
        #expect(works[18].start == 74 + 18 * 60)
        #expect(works.last?.name == "Maker")
        #expect(works.last?.start == 1214)          // after the usual 20 s rest
        #expect(works.last?.end == 1274)
        #expect(t.segments.last!.end <= t.videoLength)
    }

    @Test func segmentsAreContiguous() throws {
        for id in WorkoutTimeline.bundledIDs {
            let segs = try load(id).segments
            for (a, b) in zip(segs, segs.dropFirst()) { #expect(a.end == b.start) }
        }
    }
}

@Suite("Position at a video time")
struct PositionTests {
    @Test func beforeFirstExerciseIsIntro() throws {
        let p = try load("WxAkMuXERBE").position(at: 5)
        #expect(p.phase == .intro)
        #expect(p.remaining == 10)
        #expect(p.next?.name == "Squat + Pulse")
    }

    @Test func matchesTheDesignMockup() throws {
        let p = try load("WxAkMuXERBE").position(at: 691)
        #expect(p.segment?.name == "Dumbbell Row + 3 sec hold")
        #expect(p.segment?.exerciseNumber == 12)
        #expect(p.remaining.clockString == "0:34")
        #expect(p.next?.name == "Alternating Shoulder Press")
    }

    @Test func restShowsNextExercise() throws {
        let p = try load("WxAkMuXERBE").position(at: 67)   // exercise 1 ends at 65
        #expect(p.segment?.kind == .rest)
        #expect(p.next?.name == "Standing Knee + Toe Tap")
    }

    @Test func afterLastExerciseIsFinished() throws {
        #expect(try load("WxAkMuXERBE").position(at: 2060).phase == .finished)
    }
}

@Suite("Skip and Back")
struct NavigationTests {
    // WxAkMuXERBE: exercise n starts at 15 + (n-1)*60 for the 50/10 block.

    @Test func skipDuringExerciseGoesToTheRestBeforeTheNextOne() throws {
        // A breather and "Rest, next …" instead of being thrown straight into the next exercise.
        #expect(try load("WxAkMuXERBE").skipTarget(from: 691) == 725)     // ex 12 -> rest before ex 13
    }

    @Test func skipInTheLastMomentOfAnExerciseGoesToTheNextOne() throws {
        #expect(try load("WxAkMuXERBE").skipTarget(from: 724.7) == 735)
    }

    @Test func skipLandsOnTheRestBeforeTheNextExerciseNotAlwaysSkipped() throws {
        // ex 13 always skipped: from ex 12, land on the rest before ex 14 (ex 14 starts at 795).
        #expect(try load("WxAkMuXERBE").skipTarget(from: 691, skipping: [13]) == 785)
    }

    @Test func skipDuringRestJumpsOverTheRest() throws {
        #expect(try load("WxAkMuXERBE").skipTarget(from: 67) == 75)       // rest -> ex 2
    }

    @Test func skipDuringIntroGoesToFirstExercise() throws {
        #expect(try load("WxAkMuXERBE").skipTarget(from: 3) == 15)
    }

    @Test func skipOnLastExerciseHasNowhereToGo() throws {
        #expect(try load("WxAkMuXERBE").skipTarget(from: 2040) == nil)
    }

    @Test func backMoreThan3sInRestartsTheExercise() throws {
        #expect(try load("WxAkMuXERBE").backTarget(from: 691) == 675)
    }

    @Test func backWithin3sGoesToPreviousExercise() throws {
        #expect(try load("WxAkMuXERBE").backTarget(from: 676) == 615)
    }

    @Test func backDuringRestRestartsTheExerciseJustDone() throws {
        #expect(try load("WxAkMuXERBE").backTarget(from: 730) == 675)
    }

    @Test func backDuringIntroGoesToVideoStart() throws {
        #expect(try load("WxAkMuXERBE").backTarget(from: 10) == 0)
    }

    @Test func backOnFirstExerciseRestartsIt() throws {
        #expect(try load("WxAkMuXERBE").backTarget(from: 16) == 15)
    }
}

@Suite("Clock formatting")
struct ClockStringTests {
    @Test(arguments: [(0.0, "0:00"), (34.0, "0:34"), (33.2, "0:34"), (2073.0, "34:33")])
    func formats(_ value: Double, _ expected: String) {
        #expect(value.clockString == expected)
    }
}

@Suite("Longer break between rounds")
struct BreakBetweenRoundsTests {
    private func timeline(_ json: String) throws -> WorkoutTimeline {
        try JSONDecoder().decode(WorkoutTimeline.self, from: Data(json.utf8))
    }

    private let twoRounds = """
    {"videoID":"aaaaaaaaaaa","title":"T","videoLength":300,"firstExerciseStart":10,"usesDumbbells":false,
     "blocks":[{"name":"R1","work":40,"rest":10,"exercises":["A","B"]},
               {"name":"R2","work":30,"rest":10,"breakBefore":5,"exercises":["C"]}]}
    """

    @Test func breakLengthensTheRestBeforeTheRound() throws {
        let segs = try timeline(twoRounds).segments
        // A 10–50, rest 50–60, B 60–100, rest 100–115 (10 + 5), C 115–145
        #expect(segs.map(\.start) == [10, 50, 60, 100, 115])
        #expect(segs[3].kind == .rest && segs[3].duration == 15)
        #expect(segs.last?.end == 145)
    }

    @Test func breakIsOptional() throws {
        let json = twoRounds.replacingOccurrences(of: #","breakBefore":5"#, with: "")
        #expect(try timeline(json).segments.last?.end == 140)
    }
}
