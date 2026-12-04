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
        #expect(t.segments.first?.start == 20)
        #expect(t.segments.last?.end == 2050)
        #expect(t.segments.last!.end <= t.videoLength)
    }

    @Test func bodyweightVideoFitsItsLengthWithNoGapBetweenRounds() throws {
        let t = try load("cbKkB3POqaY")
        #expect(t.exerciseCount == 37)
        #expect(t.segments.last?.end == 1689)       // 10 s of outro in a 1699 s video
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
        #expect(p.remaining == 15)
        #expect(p.next?.name == "Squat + Pulse")
    }

    @Test func matchesTheDesignMockup() throws {
        let p = try load("WxAkMuXERBE").position(at: 696)
        #expect(p.segment?.name == "Dumbbell Row + 3 sec hold")
        #expect(p.segment?.exerciseNumber == 12)
        #expect(p.remaining.clockString == "0:34")
        #expect(p.next?.name == "Alternating Shoulder Press")
    }

    @Test func restShowsNextExercise() throws {
        let p = try load("WxAkMuXERBE").position(at: 72)   // exercise 1 ends at 70
        #expect(p.segment?.kind == .rest)
        #expect(p.next?.name == "Standing Knee + Toe Tap")
    }

    @Test func afterLastExerciseIsFinished() throws {
        #expect(try load("WxAkMuXERBE").position(at: 2060).phase == .finished)
    }
}

@Suite("Skip and Back")
struct NavigationTests {
    // WxAkMuXERBE: exercise n starts at 20 + (n-1)*60 for the 50/10 block.

    @Test func skipDuringExerciseGoesToNextExercise() throws {
        #expect(try load("WxAkMuXERBE").skipTarget(from: 696) == 740)     // ex 12 -> ex 13
    }

    @Test func skipDuringRestJumpsOverTheRest() throws {
        #expect(try load("WxAkMuXERBE").skipTarget(from: 72) == 80)       // rest -> ex 2
    }

    @Test func skipDuringIntroGoesToFirstExercise() throws {
        #expect(try load("WxAkMuXERBE").skipTarget(from: 3) == 20)
    }

    @Test func skipOnLastExerciseHasNowhereToGo() throws {
        #expect(try load("WxAkMuXERBE").skipTarget(from: 2040) == nil)
    }

    @Test func backMoreThan3sInRestartsTheExercise() throws {
        #expect(try load("WxAkMuXERBE").backTarget(from: 696) == 680)
    }

    @Test func backWithin3sGoesToPreviousExercise() throws {
        #expect(try load("WxAkMuXERBE").backTarget(from: 681) == 620)
    }

    @Test func backDuringRestRestartsTheExerciseJustDone() throws {
        #expect(try load("WxAkMuXERBE").backTarget(from: 735) == 680)
    }

    @Test func backDuringIntroGoesToVideoStart() throws {
        #expect(try load("WxAkMuXERBE").backTarget(from: 10) == 0)
    }

    @Test func backOnFirstExerciseRestartsIt() throws {
        #expect(try load("WxAkMuXERBE").backTarget(from: 21) == 20)
    }
}

@Suite("Clock formatting")
struct ClockStringTests {
    @Test(arguments: [(0.0, "0:00"), (34.0, "0:34"), (33.2, "0:34"), (2073.0, "34:33")])
    func formats(_ value: Double, _ expected: String) {
        #expect(value.clockString == expected)
    }
}
