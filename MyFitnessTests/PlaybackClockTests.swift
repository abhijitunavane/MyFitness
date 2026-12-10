import Foundation
import Testing

/// Records what the clock asks the video player to do.
private final class FakePlayer: VideoPlayerCommands {
    var plays = 0, pauses = 0
    var seeks: [Double] = []
    func play() { plays += 1 }
    func pause() { pauses += 1 }
    func seek(to time: Double) { seeks.append(time) }
}

private let t0 = Date(timeIntervalSinceReferenceDate: 1_000)

@MainActor
private func makeClock() -> (PlaybackClock, FakePlayer) {
    let clock = PlaybackClock()
    let player = FakePlayer()
    clock.player = player
    return (clock, player)
}

@MainActor
@Suite("Playback clock: while the video loads")
struct LoadingTests {
    @Test func startsLoadingAndIntendsToPlay() {
        let (clock, _) = makeClock()
        #expect(clock.mode == .loading)
        #expect(clock.isPlaying)
        #expect(clock.time == 0)
    }

    @Test func skipWhileLoadingIsAppliedWhenReady() {
        let (clock, player) = makeClock()
        clock.seek(to: 80)
        #expect(clock.time == 80)
        #expect(player.seeks.isEmpty)            // nothing to seek yet
        clock.videoReady()
        #expect(clock.mode == .video)
        #expect(player.seeks == [80])
        #expect(player.plays == 1)
    }

    @Test func earlyTimeReportsDoNotUndoTheQueuedSkip() {
        let (clock, _) = makeClock()
        clock.seek(to: 80)
        clock.videoReady()
        clock.videoTime(0.3)                     // poll from before the seek landed
        #expect(clock.time == 80)
        clock.videoTime(80.2)
        #expect(clock.time == 80.2)
    }

    @Test func pauseWhileLoadingIsHonouredWhenReady() {
        let (clock, player) = makeClock()
        clock.pause()
        #expect(!clock.isPlaying)
        clock.videoReady()
        #expect(player.plays == 0)
        #expect(!clock.isPlaying)
    }

    @Test func readyWithoutQueuedSkipJustPlays() {
        let (clock, player) = makeClock()
        clock.videoReady()
        #expect(player.seeks.isEmpty)
        #expect(player.plays == 1)
    }
}

@MainActor
@Suite("Playback clock: video mode")
struct VideoModeTests {
    @Test func staleReportsAfterSeekAreIgnored() {
        let (clock, player) = makeClock()
        clock.videoReady()
        clock.videoTime(696)
        clock.seek(to: 740)
        #expect(player.seeks == [740])
        clock.videoTime(696.25)                  // in-flight poll from before the seek
        #expect(clock.time == 740)
        clock.videoTime(740.1)
        #expect(clock.time == 740.1)
        clock.videoTime(740.35)
        #expect(clock.time == 740.35)
    }

    @Test func staleReportsAreOnlyIgnoredBriefly() {
        let (clock, _) = makeClock()
        clock.videoReady()
        clock.seek(to: 740)
        for _ in 0..<PlaybackClock.maxIgnoredReports { clock.videoTime(100) }
        #expect(clock.time == 740)
        clock.videoTime(100)                     // the video really is elsewhere: believe it
        #expect(clock.time == 100)
    }

    @Test func playerStateDrivesIsPlaying() {
        let (clock, _) = makeClock()
        clock.videoReady()
        clock.videoState(2)                      // paused
        #expect(!clock.isPlaying)
        clock.videoState(3)                      // buffering
        #expect(clock.isPlaying)
        clock.videoState(0)                      // ended
        #expect(!clock.isPlaying)
    }

    @Test func playAndPauseGoToThePlayer() {
        let (clock, player) = makeClock()
        clock.videoReady()
        clock.pause()
        clock.play()
        #expect(player.pauses == 1)
        #expect(player.plays == 2)               // once on ready, once now
    }

    @Test func loadTimeoutAfterReadyIsIgnored() {
        let (clock, _) = makeClock()
        clock.videoReady()
        clock.loadTimedOut(now: t0)
        #expect(clock.mode == .video)
    }
}

@MainActor
@Suite("Playback clock: timer-only fallback")
struct TimerFallbackTests {
    @Test func loadTimeoutSwitchesToTimerAndCounts() {
        let (clock, _) = makeClock()
        clock.loadTimedOut(now: t0)
        #expect(clock.mode == .timerOnly)
        #expect(clock.isPlaying)
        clock.tick(now: t0.addingTimeInterval(5))
        #expect(clock.time == 5)
    }

    @Test func timerStartsFromSkipMadeWhileLoading() {
        let (clock, _) = makeClock()
        clock.seek(to: 20)
        clock.loadTimedOut(now: t0)
        clock.tick(now: t0.addingTimeInterval(2))
        #expect(clock.time == 22)
    }

    @Test func timerRespectsPauseMadeWhileLoading() {
        let (clock, _) = makeClock()
        clock.pause()
        clock.loadTimedOut(now: t0)
        clock.tick(now: t0.addingTimeInterval(5))
        #expect(clock.time == 0)
    }

    @Test func goingToTheBackgroundPausesTheTimerUntilResume() {
        let (clock, _) = makeClock()
        clock.loadTimedOut(now: t0)
        clock.tick(now: t0.addingTimeInterval(4))
        clock.enteredBackground(now: t0.addingTimeInterval(5))
        #expect(!clock.isPlaying)
        // Three minutes on the lock screen, then Resume: picks up where it stopped.
        clock.tick(now: t0.addingTimeInterval(185))
        #expect(clock.time == 5)
        clock.play(now: t0.addingTimeInterval(186))
        clock.tick(now: t0.addingTimeInterval(188))
        #expect(clock.time == 7)
    }

    @Test func goingToTheBackgroundLeavesTheVideoToYouTube() {
        let (clock, player) = makeClock()
        clock.videoReady()
        clock.enteredBackground()
        #expect(clock.isPlaying && player.pauses == 0)
    }

    @Test func pauseStopsTheTimerAndPlayResumes() {
        let (clock, _) = makeClock()
        clock.loadTimedOut(now: t0)
        clock.tick(now: t0.addingTimeInterval(2))
        clock.pause(now: t0.addingTimeInterval(3))
        clock.tick(now: t0.addingTimeInterval(10))
        #expect(clock.time == 3)
        clock.play(now: t0.addingTimeInterval(10))
        clock.tick(now: t0.addingTimeInterval(11))
        #expect(clock.time == 4)
    }

    @Test func readyAfterTimeoutIsIgnored() {
        let (clock, player) = makeClock()
        clock.loadTimedOut(now: t0)
        clock.videoReady()
        #expect(clock.mode == .timerOnly)
        #expect(player.plays == 0)
    }

    @Test func videoErrorMidWorkoutKeepsThePosition() {
        let (clock, _) = makeClock()
        clock.videoReady()
        clock.videoTime(300)
        clock.videoFailed(now: t0)
        #expect(clock.mode == .timerOnly)
        clock.tick(now: t0.addingTimeInterval(1))
        #expect(clock.time == 301)
    }

    @Test func seekInTimerModeMovesTheClockOnly() {
        let (clock, player) = makeClock()
        clock.loadTimedOut(now: t0)
        clock.seek(to: 740)
        #expect(clock.time == 740)
        #expect(player.seeks.isEmpty)
    }

    @Test func ticksDoNothingOutsideTimerMode() {
        let (clock, _) = makeClock()
        clock.tick(now: t0)
        clock.tick(now: t0.addingTimeInterval(5))
        #expect(clock.time == 0)
    }
}

@Suite("YouTube video IDs")
struct VideoIDTests {
    @Test(arguments: ["WxAkMuXERBE", "cbKkB3POqaY", "a-b_c123456"])
    func acceptsRealIDs(_ id: String) { #expect(WorkoutTimeline.isValidVideoID(id)) }

    @Test(arguments: ["", "short", "WxAkMuXERBE1", "abc'};alert(1)//", "WxAkMuXERB!", "WxAkMuXERBÉ"])
    func rejectsAnythingElse(_ id: String) { #expect(!WorkoutTimeline.isValidVideoID(id)) }

    @Test func bundledTimelinesHaveValidIDs() {
        for id in WorkoutTimeline.bundledIDs { #expect(WorkoutTimeline.isValidVideoID(id)) }
    }
}

@MainActor
@Suite("Playback clock: smooth between the video's time reports")
struct SmoothingTests {
    /// A playing video that last reported 100 s at t0.
    private func playing(at time: Double = 100) -> (PlaybackClock, FakePlayer) {
        let (clock, player) = makeClock()
        clock.videoReady()
        clock.videoState(1)
        clock.videoTime(time, now: t0)
        return (clock, player)
    }

    @Test func keepsCountingBetweenReports() {
        let (clock, _) = playing()
        clock.tick(now: t0.addingTimeInterval(0.2))
        #expect(abs(clock.time - 100.2) < 0.001)
    }

    @Test func holdsStillWhilePaused() {
        let (clock, _) = playing()
        clock.videoState(2)
        clock.videoTime(100, now: t0)
        clock.tick(now: t0.addingTimeInterval(0.2))
        #expect(clock.time == 100)
    }

    @Test func holdsStillWhileBuffering() {
        let (clock, _) = playing()
        clock.videoState(3)
        clock.tick(now: t0.addingTimeInterval(0.2))
        #expect(clock.time == 100)
    }

    @Test func neverRunsFarAheadOfTheLastReport() {
        // Reports stopped (say the web view stalled): don't invent more than a second.
        let (clock, _) = playing()
        clock.tick(now: t0.addingTimeInterval(5))
        #expect(clock.time == 100 + PlaybackClock.maxExtrapolation)
    }

    @Test func aSlightlyLateReportDoesNotTickBackwards() {
        let (clock, _) = playing()
        clock.tick(now: t0.addingTimeInterval(0.25))           // 100.25
        clock.videoTime(100.2, now: t0.addingTimeInterval(0.26))
        #expect(abs(clock.time - 100.25) < 0.001)
        clock.tick(now: t0.addingTimeInterval(0.5))            // 100.2 + 0.24
        #expect(abs(clock.time - 100.44) < 0.001)
    }

    @Test func aRealJumpBackIsTakenAtOnce() {
        // e.g. the user scrubbed back in YouTube's own controls
        let (clock, _) = playing()
        clock.videoTime(90, now: t0.addingTimeInterval(0.25))
        #expect(clock.time == 90)
    }

    @Test func doesNotCountPastASeekThatHasNotLanded() {
        let (clock, _) = playing()
        clock.seek(to: 740)
        clock.tick(now: t0.addingTimeInterval(0.25))
        #expect(clock.time == 740)
    }
}
