import Foundation
import Testing

private let t0 = Date(timeIntervalSinceReferenceDate: 2_000)

@Suite("Workout snapshot (phone → watch)")
struct SnapshotTests {
    @Test func playingSnapshotExtrapolatesTime() {
        let s = WorkoutSnapshot(videoID: "WxAkMuXERBE", time: 696, isPlaying: true, sentAt: t0)
        #expect(s.estimatedTime(at: t0.addingTimeInterval(4)) == 700)
    }

    @Test func pausedSnapshotHoldsTime() {
        let s = WorkoutSnapshot(videoID: "WxAkMuXERBE", time: 696, isPlaying: false, sentAt: t0)
        #expect(s.estimatedTime(at: t0.addingTimeInterval(30)) == 696)
    }

    @Test func clockSkewNeverRunsTimeBackwards() {
        // Watch clock slightly behind the phone's: never show a time earlier than sent.
        let s = WorkoutSnapshot(videoID: "WxAkMuXERBE", time: 696, isPlaying: true, sentAt: t0)
        #expect(s.estimatedTime(at: t0.addingTimeInterval(-2)) == 696)
    }

    @Test func roundTripsThroughAMessageDictionary() throws {
        let s = WorkoutSnapshot(videoID: "cbKkB3POqaY", time: 39.5, isPlaying: true, sentAt: t0)
        let back = try #require(WorkoutSnapshot(message: s.message))
        #expect(back == s)
    }

    @Test func rejectsMessagesThatAreNotSnapshots() {
        #expect(WorkoutSnapshot(message: [:]) == nil)
        #expect(WorkoutSnapshot(message: ["command": "skip"]) == nil)
        #expect(WorkoutSnapshot(message: ["snapshot": Data("nope".utf8)]) == nil)
    }
}

@Suite("When the phone sends a snapshot")
struct ThrottleTests {
    private let last = WorkoutSnapshot(videoID: "WxAkMuXERBE", time: 100, isPlaying: true, sentAt: t0)

    @Test func firstSnapshotIsAlwaysSent() {
        let s = WorkoutSnapshot(videoID: "WxAkMuXERBE", time: 0, isPlaying: true, sentAt: t0)
        #expect(SnapshotThrottle.shouldSend(s, lastSent: nil))
    }

    @Test func steadyPlaybackIsNotResentEveryTick() {
        let s = WorkoutSnapshot(videoID: "WxAkMuXERBE", time: 101, isPlaying: true, sentAt: t0.addingTimeInterval(1))
        #expect(!SnapshotThrottle.shouldSend(s, lastSent: last))
    }

    @Test func playPauseChangeIsSentAtOnce() {
        let s = WorkoutSnapshot(videoID: "WxAkMuXERBE", time: 100.2, isPlaying: false, sentAt: t0.addingTimeInterval(0.2))
        #expect(SnapshotThrottle.shouldSend(s, lastSent: last))
    }

    @Test func seekIsSentAtOnce() {
        // 1 s later the watch expects ~101; the phone is at 160 after a Skip.
        let s = WorkoutSnapshot(videoID: "WxAkMuXERBE", time: 160, isPlaying: true, sentAt: t0.addingTimeInterval(1))
        #expect(SnapshotThrottle.shouldSend(s, lastSent: last))
    }

    @Test func drift_isCorrectedPeriodically() {
        let s = WorkoutSnapshot(videoID: "WxAkMuXERBE", time: 105, isPlaying: true,
                                sentAt: t0.addingTimeInterval(SnapshotThrottle.refreshInterval))
        #expect(SnapshotThrottle.shouldSend(s, lastSent: last))
    }

    @Test func differentVideoIsSentAtOnce() {
        let s = WorkoutSnapshot(videoID: "cbKkB3POqaY", time: 100, isPlaying: true, sentAt: t0.addingTimeInterval(0.1))
        #expect(SnapshotThrottle.shouldSend(s, lastSent: last))
    }
}

@Suite("Watch commands (watch → phone)")
struct CommandTests {
    @Test(arguments: [WatchCommand.skip, .back, .togglePlay])
    func roundTripsThroughAMessageDictionary(_ c: WatchCommand) {
        #expect(WatchCommand(message: c.message) == c)
    }

    @Test func rejectsUnknownCommands() {
        #expect(WatchCommand(message: ["command": "explode"]) == nil)
        #expect(WatchCommand(message: [:]) == nil)
    }
}

/// Minimal player so the clock is in video mode.
private final class NullPlayer: VideoPlayerCommands {
    var seeks: [Double] = []
    var pauses = 0
    func play() {}
    func pause() { pauses += 1 }
    func seek(to time: Double) { seeks.append(time) }
}

@MainActor
@Suite("Phone applies watch commands")
struct ApplyCommandTests {
    private func setup(at time: Double) throws -> (PlaybackClock, NullPlayer, WorkoutTimeline) {
        final class Token {}
        let timeline = try #require(WorkoutTimeline.bundled("WxAkMuXERBE", bundle: Bundle(for: Token.self)))
        let clock = PlaybackClock()
        let player = NullPlayer()
        clock.player = player
        clock.videoReady()
        clock.videoTime(time)
        return (clock, player, timeline)
    }

    @Test func skipSeeksToTheRestBeforeTheNextExercise() throws {
        let (clock, player, timeline) = try setup(at: 691)
        clock.apply(.skip, timeline: timeline)
        #expect(player.seeks.last == 725)
    }

    @Test func skipOnLastExerciseDoesNothing() throws {
        let (clock, player, timeline) = try setup(at: 2040)
        clock.apply(.skip, timeline: timeline)
        #expect(player.seeks.isEmpty)
    }

    @Test func backRestartsTheExercise() throws {
        let (clock, player, timeline) = try setup(at: 691)
        clock.apply(.back, timeline: timeline)
        #expect(player.seeks.last == 675)
    }

    @Test func togglePlayPausesWhenPlaying() throws {
        let (clock, player, timeline) = try setup(at: 691)
        clock.apply(.togglePlay, timeline: timeline)
        #expect(player.pauses == 1)
    }
}

@Suite("Workout ended (phone → watch)")
struct EndedMessageTests {
    @Test func recognisesItsOwnMessage() {
        #expect(WorkoutEnded.matches(WorkoutEnded.message))
    }

    @Test func isNotConfusedWithSnapshotsOrCommands() {
        let s = WorkoutSnapshot(videoID: "WxAkMuXERBE", time: 1, isPlaying: true, sentAt: t0)
        #expect(!WorkoutEnded.matches(s.message))
        #expect(!WorkoutEnded.matches(WatchCommand.skip.message))
        #expect(WorkoutSnapshot(message: WorkoutEnded.message) == nil)
    }
}

@Suite("Watch keeps the right snapshot")
struct SnapshotAcceptanceTests {
    private let s = WorkoutSnapshot(videoID: "WxAkMuXERBE", time: 100, isPlaying: true, sentAt: t0)

    @Test func anySnapshotReplacesNothing() {
        #expect(s.supersedes(nil))
    }

    @Test func newerReplacesOlder() {
        let newer = WorkoutSnapshot(videoID: "WxAkMuXERBE", time: 101, isPlaying: true, sentAt: t0.addingTimeInterval(1))
        #expect(newer.supersedes(s))
        #expect(!s.supersedes(newer))   // a late-arriving older one is ignored
    }

    @Test func recentSnapshotIsNotStale() {
        #expect(!s.isStale(at: t0.addingTimeInterval(60)))
    }

    @Test func snapshotLeftByAKilledPhoneAppGoesStale() {
        // The phone refreshes every 5 s while the player is open; one this old means it's gone.
        #expect(s.isStale(at: t0.addingTimeInterval(WorkoutSnapshot.maxAge + 1)))
    }
}
