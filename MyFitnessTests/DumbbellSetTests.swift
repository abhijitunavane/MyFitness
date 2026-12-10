import Foundation
import Testing

/// Squats (dumbbells), Jacks, Thrusters, then a cool-down stretch.
private let timeline = WorkoutTimeline(videoID: "abcdefghijk", title: "T", videoLength: 400, usesDumbbells: true, segments: [
    Segment(kind: .work, name: "Squats", block: "Workout", exerciseNumber: 0, start: 10, duration: 40),
    Segment(kind: .work, name: "Jacks", block: "Workout", exerciseNumber: 0, start: 60, duration: 40),
    Segment(kind: .work, name: "Thrusters", block: "Workout", exerciseNumber: 0, start: 110, duration: 40),
    Segment(kind: .work, name: "Quad Stretch", block: "Cool-down", exerciseNumber: 0, start: 160, duration: 30),
])

@Suite("Dumbbell sizes")
struct DumbbellSetTests {
    private let mine = DumbbellSet(owned: [2, 3, 4, 5, 6, 8], adjustable: false)

    @Test func aWeightIsRoundedToAPairYouOwn() {
        #expect(mine.nearest(5) == 5)
        #expect(mine.nearest(7) == 6)          // between 6 and 8: the lighter
        #expect(mine.nearest(7.5) == 8)
        #expect(mine.nearest(1) == 2)
        #expect(mine.nearest(20) == 8)
    }

    @Test func adjustableDumbbellsTakeAnyHalfKilo() {
        let adjustable = DumbbellSet(owned: [2, 4], adjustable: true)
        #expect(adjustable.nearest(7) == 7)
        #expect(adjustable.nearest(3.3) == 3.5)
        #expect(adjustable.choices.first == 0.5)
        #expect(adjustable.choices.contains(7.5))
        #expect(DumbbellSet(owned: [], adjustable: false).nearest(3) == 3)
    }

    @Test func tappingASizeAddsOrRemovesIt() {
        var set = mine
        set.toggle(10)
        #expect(set.owned == [2, 3, 4, 5, 6, 8, 10])
        set.toggle(3)
        #expect(set.owned == [2, 4, 5, 6, 8, 10])
        #expect(set.choices == [2, 4, 5, 6, 8, 10])
    }

    @Test func thePhonesSetGoesToTheWatch() {
        let message = mine.merged(into: ["other": 1])
        #expect(message["other"] as? Int == 1)
        #expect(DumbbellSet(message: message) == mine)
        #expect(DumbbellSet(message: ["other": 1]) == nil)
    }

    @Test func theSetIsKept() {
        let defaults = UserDefaults(suiteName: "dumbbells-\(UUID())")!
        let settings = DumbbellSettings(defaults: defaults)
        #expect(settings.set == .standard)
        var changes = 0
        settings.onChange = { changes += 1 }
        settings.set.toggle(12)
        #expect(changes == 1)
        #expect(DumbbellSettings(defaults: defaults).set.owned.contains(12))
    }

    // MARK: Each exercise's weight

    @Test func planIsThisPhasesWeightInASizeYouOwn() {
        #expect(timeline.plannedKg(exercise: 1, planKg: 7, dumbbells: mine) == 6)
        // The cool-down and a workout without dumbbells have none.
        #expect(timeline.plannedKg(exercise: 4, planKg: 7, dumbbells: mine) == nil)
        var bodyweight = timeline
        bodyweight = WorkoutTimeline(videoID: "x", title: "B", videoLength: 400, usesDumbbells: false,
                                     segments: timeline.segments.filter { $0.kind == .work })
        #expect(bodyweight.plannedKg(exercise: 1, planKg: 5, dumbbells: mine) == nil)
    }

    @Test func aWeightPickedForAnExerciseWins() {
        var t = timeline
        t.exerciseKg = [2: 0, 3: 4]
        #expect(t.plannedKg(exercise: 2, planKg: 5, dumbbells: mine) == nil)     // None
        #expect(t.plannedKg(exercise: 3, planKg: 5, dumbbells: mine) == 4)
        #expect(t.plannedKg(exercise: 1, planKg: 5, dumbbells: mine) == 5)       // Plan
        #expect(t.plannedWeights(planKg: 5, dumbbells: mine) == [1: 5, 3: 4])
    }

    @Test func weightsAreSavedWithTheWorkoutAndOldOnesStillLoad() throws {
        var t = timeline
        t.exerciseKg = [3: 6]
        let copy = try JSONDecoder().decode(WorkoutTimeline.self, from: JSONEncoder().encode(t))
        #expect(copy.exerciseKg == [3: 6])
        #expect(WorkoutTimeline.find(PlannedWorkout.dumbbellHIIT)?.exerciseKg == nil)
    }

    @Test func theEditorKeepsEachRowsWeight() {
        var t = timeline
        t.exerciseKg = [1: 3, 2: 0]
        var draft = TimelineDraft(t)
        #expect(draft.items.map(\.kg) == [3, 0, nil, nil])
        // Moving Thrusters before Squats keeps its own weight with it.
        draft.items[2].start = 0
        draft.items[2].duration = 8
        draft.items[2].kg = 8
        let saved = draft.timeline
        #expect(saved?.segments.first?.name == "Thrusters")
        #expect(saved?.exerciseKg == [1: 8, 2: 3, 3: 0])
    }

    @Test func sameForAllLeavesNoneAlone() {
        let items = [DraftItem(name: "A", start: 0, duration: 10), DraftItem(name: "B", start: 20, duration: 10, kg: 0)]
        #expect(TimelineDraft.settingAll(items, to: 5).map(\.kg) == [5, 0])
        #expect(TimelineDraft.settingAll(items, to: nil).map(\.kg) == [nil, 0])
    }

    // MARK: Summary and the coach

    @Test func theSummaryStartsFromEachExercisesWeight() {
        var t = timeline
        t.exerciseKg = [2: 0]
        let list = ExerciseWeights.initial(t, planKg: 5, dumbbells: mine, skipping: [3])
        #expect(list.map(\.name) == ["Squats", "Jacks"])
        #expect(list.map(\.kg) == [5, 0])
    }

    @Test func theRestSaysTheWeightWhenItChanges() {
        let weights: [Int: Double] = [1: 5, 2: 5, 3: 6]
        #expect(CueSchedule.cues(timeline, from: 49.9, to: 50.1, weights: weights) == [.rest(next: "Jacks")])
        #expect(CueSchedule.cues(timeline, from: 99.9, to: 100.1, weights: weights) == [.rest(next: "Thrusters", kg: 6)])
        // Down to none: nothing to pick up, so nothing said.
        #expect(CueSchedule.cues(timeline, from: 49.9, to: 50.1, weights: [1: 5]) == [.rest(next: "Jacks")])
        // Picking dumbbells up again after a move without them.
        #expect(CueSchedule.cues(timeline, from: 99.9, to: 100.1, weights: [1: 5, 3: 5]) == [.rest(next: "Thrusters", kg: 5)])
    }

    @Test func kilosAreSpokenNaturally() {
        #expect(Cue.rest(next: "Thrusters", kg: 5).spoken == "Rest. Next, Thrusters, 5 kilos")
        #expect(Cue.rest(next: "Curls", kg: 1).spoken == "Rest. Next, Curls, 1 kilo")
        #expect(Cue.rest(next: "Curls", kg: 7.5).spoken == "Rest. Next, Curls, 7.5 kilos")
    }

    @Test func thePlansSuggestionUsesYourPairs() {
        var program = Program.standard
        program.dumbbells = DumbbellSet(owned: [2, 4, 6], adjustable: false)
        // Month 1 suggests 3 kg; you own 2 and 4, so it's the lighter 2.
        #expect(program.suggestedKg(on: program.start) == 2)
        #expect(Program.standard.suggestedKg(on: Program.standard.start) == 3)
    }

    // MARK: Review fixes

    /// A day in a lighter week (every 4th) of months 4–6.
    private func lighterDayLate(_ program: Program) throws -> Date {
        let from = try #require(program.calendar.date(byAdding: .month, value: 4, to: program.start))
        let days = (0..<60).compactMap { program.calendar.date(byAdding: .day, value: $0, to: from) }
        return try #require(days.first { program.isLighterWeek(on: $0) })
    }

    @Test func aLighterWeekIsLighterWithYourPairs() throws {
        var program = Program.standard
        program.dumbbells = mine
        let day = try lighterDayLate(program)
        // Months 4–6 plan 7 kg: 6 with these pairs, and the next pair down in a lighter week.
        #expect(program.usualKg(on: day) == 6)
        #expect(program.lighterKg(on: day) == 5)
        #expect(program.suggestedKg(on: day) == 5)
        // Owning one pair, a lighter week can't be lighter.
        program.dumbbells = DumbbellSet(owned: [5], adjustable: false)
        #expect(program.lighterKg(on: day) == 5)
    }

    @Test func noLighterWeekBannerWhenItCantBeLighter() throws {
        var program = Program.standard
        program.dumbbells = DumbbellSet(owned: [5], adjustable: false)
        let videos = try ["cbKkB3POqaY", "WxAkMuXERBE"].map { try #require(WorkoutTimeline.bundled($0, bundle: Bundle(for: Token.self))) }
        var day = try lighterDayLate(program)
        // A Tuesday or Thursday: the dumbbell video.
        while ![3, 5].contains(program.calendar.component(.weekday, from: day)) {
            day = program.calendar.date(byAdding: .day, value: 1, to: day)!
        }
        #expect(WatchToday(program: program, workouts: videos, on: day).lighterWeek == nil)
    }

    @Test func sameForAllLeavesTheCoolDownAlone() {
        let items = [DraftItem(name: "A", start: 0, duration: 10),
                     DraftItem(name: "Stretch", start: 20, duration: 10, block: "Cool-down")]
        #expect(TimelineDraft.settingAll(items, to: 5).map(\.kg) == [5, nil])
    }

    @Test func aPatternKeepsEachRowsWeight() {
        var draft = TimelineDraft(timeline)
        draft.items[0].kg = 8
        draft.items[1].kg = 0
        draft.fillPattern(firstStart: 10, work: 30, rest: 10, count: 4)
        #expect(draft.items.map(\.kg) == [8, 0, nil, nil])
    }

    @Test func theSummaryTakesTheWatchsWeightForPlanRows() {
        var t = timeline
        t.exerciseKg = [1: 3, 2: 0]
        let list = ExerciseWeights.initial(t, planKg: 5, dumbbells: mine, recordedKg: 6.5)
        // Picked weights and None stay; a Plan row takes the weight turned on the watch, in a pair you own.
        #expect(list.map(\.kg) == [3, 0, 6])
    }
}

private final class Token {}
