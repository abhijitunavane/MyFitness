import Foundation
import Testing

/// 10 s intro, Squats 10–50, rest 50–60, Lunges 60–100, rest 100–110, Plank 110–150.
private let timeline = WorkoutTimeline(videoID: "abcdefghijk", title: "T", videoLength: 200, usesDumbbells: false, segments: [
    Segment(kind: .work, name: "Squats", block: "Workout", exerciseNumber: 0, start: 10, duration: 40),
    Segment(kind: .work, name: "Lunges", block: "Workout", exerciseNumber: 0, start: 60, duration: 40),
    Segment(kind: .work, name: "Plank", block: "Workout", exerciseNumber: 0, start: 110, duration: 40),
])

/// Plays from `a` to `b` in 0.25 s steps, as the phone's clock does, collecting every cue.
private func play(_ a: Double, _ b: Double, skipping: Set<Int> = []) -> [Cue] {
    var cues: [Cue] = []
    var t = a
    while t < b {
        let next = min(t + 0.25, b)
        cues += CueSchedule.cues(timeline, from: t, to: next, skipping: skipping)
        t = next
    }
    return cues
}

@Suite("Coaching cues")
struct CueScheduleTests {
    @Test func countsDownIntoTheFirstExerciseAndSaysGo() {
        #expect(play(5, 11) == [.countdown(3), .countdown(2), .countdown(1), .go("Squats", last: false)])
    }

    @Test func restNamesWhatsNext() {
        #expect(play(46, 51) == [.countdown(3), .countdown(2), .countdown(1), .rest(next: "Lunges")])
    }

    @Test func theLastExerciseIsCalledOutAndTheEndIsCheered() {
        #expect(play(105, 111).last == .go("Plank", last: true))
        #expect(play(146, 151) == [.countdown(3), .countdown(2), .countdown(1), .finished])
    }

    @Test func quietInTheMiddleOfAnExercise() {
        #expect(play(15, 45).isEmpty)
    }

    @Test func aSeekGivesNoBurstOfCues() {
        #expect(CueSchedule.cues(timeline, from: 5, to: 95).isEmpty)     // jumped over many boundaries
        #expect(CueSchedule.cues(timeline, from: 90, to: 20).isEmpty)    // went back
    }

    @Test func landingOnAnExerciseAfterASkipNamesIt() {
        #expect(CueSchedule.cues(timeline, from: 20, to: 60) == [.go("Lunges", last: false)])
        #expect(CueSchedule.cues(timeline, from: 20, to: 110) == [.go("Plank", last: true)])
    }

    @Test func alwaysSkippedExercisesAreLeftOut() {
        // Lunges (2) always skipped: the rest names Plank, and there's no countdown into Lunges.
        #expect(play(46, 51, skipping: [2]) == [.countdown(3), .countdown(2), .countdown(1), .rest(next: "Plank")])
        #expect(play(56, 61, skipping: [2]).isEmpty)
        // Plank (3) always skipped: Lunges is the last one.
        #expect(play(59, 61, skipping: [3]).last == .go("Lunges", last: true))
    }

    @Test func landingOnARestAfterASkipSaysRestAndWhatsNext() {
        // Skip now lands at the start of the rest before the next exercise.
        #expect(CueSchedule.cues(timeline, from: 20, to: 50) == [.rest(next: "Lunges")])
        #expect(CueSchedule.cues(timeline, from: 20, to: 50, skipping: [2]) == [.rest(next: "Plank")])
        #expect(CueSchedule.cues(timeline, from: 20, to: 55).isEmpty)        // the middle of a rest: quiet
    }

    @Test func goingBackToAnExerciseNamesIt() {
        #expect(CueSchedule.cues(timeline, from: 75, to: 60) == [.go("Lunges", last: false)])
        #expect(CueSchedule.cues(timeline, from: 75, to: 30).isEmpty)
    }

    @Test func spokenText() {
        #expect(Cue.countdown(2).spoken == "2")
        #expect(Cue.go("Squats", last: false).spoken == "Squats")
        #expect(Cue.go("Plank", last: true).spoken == "Last one. Plank")
        #expect(Cue.rest(next: "Lunges").spoken == "Rest. Next, Lunges")
        #expect(Cue.rest(next: nil).spoken == "Rest")
        #expect(Cue.finished.spoken == "Workout complete. Well done")
    }
}

@Suite("Cue tracker")
struct CueTrackerTests {
    @Test func firstUpdateOnlyRemembersTheTime() {
        var t = CueTracker()
        #expect(t.update(timeline, time: 9.5, isPlaying: true).isEmpty)
        #expect(t.update(timeline, time: 10.2, isPlaying: true) == [.go("Squats", last: false)])
    }

    @Test func aSmallStepBackIsNoiseAndDoesntRepeatACue() {
        var t = CueTracker()
        _ = t.update(timeline, time: 9.5, isPlaying: true)
        #expect(t.update(timeline, time: 10.5, isPlaying: true) == [.go("Squats", last: false)])
        #expect(t.update(timeline, time: 9.8, isPlaying: true).isEmpty)       // the watch's estimate corrected
        #expect(t.update(timeline, time: 10.6, isPlaying: true).isEmpty)      // no second "go"
    }

    @Test func aRealSeekBackStartsAgainFromThere() {
        var t = CueTracker()
        _ = t.update(timeline, time: 70, isPlaying: true)
        #expect(t.update(timeline, time: 60, isPlaying: true) == [.go("Lunges", last: false)])
        #expect(t.update(timeline, time: 60.5, isPlaying: true).isEmpty)
    }

    @Test func theWatchHearsTheWholeCountdown() {
        // The watch updates every half second and allows 2.5 s between updates before calling it a seek.
        var t = CueTracker(maxStep: 2.5)
        var cues: [Cue] = []
        var time = 5.0
        while time <= 11 { cues += t.update(timeline, time: time, isPlaying: true); time += 0.5 }
        #expect(cues == [.countdown(3), .countdown(2), .countdown(1), .go("Squats", last: false)])
    }

    @Test func onlyAStartOrTheFirstCountdownCutsOffSpeech() {
        // "3" may cut off a long "Rest. Next, …"; "2" and "1" never cut off the number before.
        #expect(Cue.countdown(3).interrupts)
        #expect(!Cue.countdown(2).interrupts)
        #expect(!Cue.countdown(1).interrupts)
        #expect(Cue.go("Squats", last: false).interrupts)
        #expect(!Cue.rest(next: "Lunges").interrupts)
        #expect(!Cue.finished.interrupts)
    }

    @Test func silentWhilePaused() {
        var t = CueTracker()
        _ = t.update(timeline, time: 9, isPlaying: true)
        #expect(t.update(timeline, time: 10.5, isPlaying: false).isEmpty)
        #expect(t.update(timeline, time: 11, isPlaying: true).isEmpty)
    }
}

@Suite("Cue settings")
struct CueSettingsTests {
    @Test func bothOnByDefaultAndRemembered() {
        let d = UserDefaults(suiteName: "cues-\(UUID().uuidString)")!
        let s = CueSettings(defaults: d)
        #expect(s.haptics && s.speech)
        s.speech = false
        #expect(CueSettings(defaults: d).speech == false)
        #expect(CueSettings(defaults: d).haptics)
    }

    @Test func theWatchGetsTheSpeechSwitchFromThePhone() {
        // Cues are spoken on the watch now; the switch lives in the phone's Settings.
        let phone = CueSettings(defaults: UserDefaults(suiteName: "cues-\(UUID().uuidString)")!)
        var changes = 0
        phone.onChange = { changes += 1 }
        phone.speech = false
        #expect(changes == 1)
        let watch = CueSettings(defaults: UserDefaults(suiteName: "cues-\(UUID().uuidString)")!)
        watch.apply(message: phone.merged(into: [:]))
        #expect(watch.speech == false && watch.haptics)
    }

    @Test func theWatchGetsTheHapticsSwitchFromThePhone() {
        let phone = CueSettings(defaults: UserDefaults(suiteName: "cues-\(UUID().uuidString)")!)
        var changes = 0
        phone.onChange = { changes += 1 }
        phone.haptics = false
        #expect(changes == 1)
        let message = phone.merged(into: ["x": 1])
        #expect(message["x"] as? Int == 1)
        let watch = CueSettings(defaults: UserDefaults(suiteName: "cues-\(UUID().uuidString)")!)
        watch.apply(message: message)
        #expect(watch.haptics == false)
        watch.apply(message: ["x": 1])          // nothing about cues: unchanged
        #expect(watch.haptics == false)
    }

    @Test func lowerMusicIsOnByDefaultAndReachesTheWatch() {
        let phone = CueSettings(defaults: UserDefaults(suiteName: "cues-\(UUID().uuidString)")!)
        #expect(phone.duckMusic)
        var changes = 0
        phone.onChange = { changes += 1 }
        phone.duckMusic = false
        #expect(changes == 1)
        let watch = CueSettings(defaults: UserDefaults(suiteName: "cues-\(UUID().uuidString)")!)
        watch.apply(message: phone.merged(into: [:]))
        #expect(watch.duckMusic == false && watch.speech)
    }
}
