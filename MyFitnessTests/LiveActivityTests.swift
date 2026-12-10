import Foundation
import Testing

/// 10 s intro, Squats 10–50, rest 50–60, Lunges 60–100.
private let timeline = WorkoutTimeline(videoID: "abcdefghijk", title: "Leg day", videoLength: 120, usesDumbbells: false, segments: [
    Segment(kind: .work, name: "Squats", block: "Workout", exerciseNumber: 0, start: 10, duration: 40),
    Segment(kind: .work, name: "Lunges", block: "Workout", exerciseNumber: 0, start: 60, duration: 40),
])
private let now = Date(timeIntervalSinceReferenceDate: 1_000_000)

@Suite("Live Activity")
struct LiveActivityStateTests {
    @Test func duringAnExercise() {
        let s = WorkoutActivityState(timeline, time: 20, isPlaying: true, now: now)
        #expect(s.title == "Squats")
        #expect(s.phase == .work)
        #expect(s.exercise == 1 && s.exerciseCount == 2)
        #expect(s.next == "Lunges")
        #expect(s.endsAt == now.addingTimeInterval(30))
        #expect(s.pausedRemaining == nil)
    }

    @Test func duringARestAndTheIntro() {
        let rest = WorkoutActivityState(timeline, time: 55, isPlaying: true, now: now)
        #expect(rest.phase == .rest && rest.title == "Rest" && rest.next == "Lunges")
        let intro = WorkoutActivityState(timeline, time: 4, isPlaying: true, now: now)
        #expect(intro.phase == .rest && intro.title == "Get ready" && intro.next == "Squats")
        #expect(intro.endsAt == now.addingTimeInterval(6))
    }

    @Test func pausedFreezesTheCountdown() {
        let s = WorkoutActivityState(timeline, time: 20, isPlaying: false, now: now)
        #expect(s.pausedRemaining == 30)
    }

    @Test func finished() {
        let s = WorkoutActivityState(timeline, time: 110, isPlaying: true, now: now)
        #expect(s.phase == .finished && s.title == "Done")
    }

    @Test func finishedStaysQuiet() {
        let a = WorkoutActivityState(timeline, time: 110, isPlaying: true, now: now)
        let b = WorkoutActivityState(timeline, time: 112, isPlaying: true, now: now.addingTimeInterval(2))
        #expect(!b.differsEnough(from: a))
    }

    @Test func goingToTheBackgroundFreezesIt() {
        let s = WorkoutActivityState(timeline, time: 20, isPlaying: true, now: now).paused(at: now.addingTimeInterval(5))
        #expect(s.pausedRemaining == 25)
        #expect(WorkoutActivityState(timeline, time: 110, isPlaying: true, now: now).paused(at: now).pausedRemaining == nil)
    }

    @Test func alwaysSkippedExercisesAreNotNext() {
        let s = WorkoutActivityState(timeline, time: 20, isPlaying: true, now: now, skipping: [2])
        #expect(s.next == nil)
    }

    @Test func updatesOnlyWhenSomethingVisibleChanges() {
        let a = WorkoutActivityState(timeline, time: 20, isPlaying: true, now: now)
        // A tenth of a second later: the same segment, the same end time give or take clock noise.
        let b = WorkoutActivityState(timeline, time: 20.1, isPlaying: true, now: now.addingTimeInterval(0.1))
        #expect(!b.differsEnough(from: a))
        // The countdown drifted by over a second (a buffering video): send it.
        let c = WorkoutActivityState(timeline, time: 21, isPlaying: true, now: now.addingTimeInterval(3))
        #expect(c.differsEnough(from: a))
        #expect(WorkoutActivityState(timeline, time: 52, isPlaying: true, now: now).differsEnough(from: a))
        #expect(WorkoutActivityState(timeline, time: 20, isPlaying: false, now: now).differsEnough(from: a))
    }
}

@Suite("Share card")
struct ShareCardTests {
    @Test func summarisesAWorkout() {
        let r = WorkoutRecord(id: UUID(), kind: .video, videoID: "cbKkB3POqaY", title: "Bodyweight HIIT",
                              start: now, duration: 1680, exercisesDone: 35, exerciseCount: 37,
                              activeEnergy: 312.4, averageHeartRate: 151.6, dumbbellKg: nil)
        let card = ShareCard(record: r, streak: 4)
        #expect(card.title == "Bodyweight HIIT")
        #expect(card.stats.map(\.value) == ["28:00", "312", "152", "35/37"])
        #expect(card.stats.map(\.label) == ["time", "kcal", "avg bpm", "exercises"])
        #expect(card.footer == "4-day streak")
    }

    @Test func leavesOutWhatIsntKnown() {
        let r = WorkoutRecord(id: UUID(), kind: .walk, videoID: nil, title: "Brisk walk",
                              start: now, duration: 2700, exercisesDone: nil, exerciseCount: nil,
                              activeEnergy: nil, averageHeartRate: nil, dumbbellKg: 6)
        let card = ShareCard(record: r, streak: 0)
        #expect(card.stats.map(\.label) == ["time", "kg"])
        #expect(card.footer == nil)
    }
}

@Suite("Live Activity Resume")
struct LiveActivityResumeTests {
    @Test func resumeShowsUntilTheWorkoutIsFinished() {
        #expect(WorkoutActivityState(timeline, time: 20, isPlaying: false, now: now).showsResume)
        #expect(WorkoutActivityState(timeline, time: 55, isPlaying: true, now: now).showsResume)
        #expect(WorkoutActivityState(timeline, time: 4, isPlaying: false, now: now).showsResume)
        #expect(!WorkoutActivityState(timeline, time: 110, isPlaying: false, now: now).showsResume)
    }

    @Test func theResumeLinkIsRecognised() {
        #expect(WorkoutActivityLink.isResume(WorkoutActivityLink.resume))
        #expect(WorkoutActivityLink.isResume(URL(string: "myfitness://resume")!))
        #expect(!WorkoutActivityLink.isResume(URL(string: "myfitness://water")!))
        #expect(!WorkoutActivityLink.isResume(URL(string: "https://resume")!))
    }
}
