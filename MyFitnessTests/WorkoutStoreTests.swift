import Foundation
import Testing

private final class StoreToken {}
private let testBundle = Bundle(for: StoreToken.self)

private func tempDir() -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("store-\(UUID().uuidString)")
    try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

private func makeStore(_ dir: URL) -> WorkoutStore {
    WorkoutStore(directory: dir, bundle: testBundle)
}

private func custom(_ id: String = "abcdefghijk", title: String = "Imported") -> WorkoutTimeline {
    WorkoutTimeline(videoID: id, title: title, videoLength: 300, usesDumbbells: false, segments: [
        Segment(kind: .work, name: "Squats", block: "Workout", exerciseNumber: 0, start: 10, duration: 40),
        Segment(kind: .rest, name: "Rest", block: "Workout", exerciseNumber: 0, start: 50, duration: 20),
        Segment(kind: .work, name: "Lunges", block: "Workout", exerciseNumber: 0, start: 70, duration: 40),
    ])
}

@Suite("Custom segments")
struct CustomSegmentTests {
    @Test func segmentsAreNumberedAndKeptInOrder() {
        let t = custom()
        #expect(t.exerciseCount == 2)
        #expect(t.segments.map(\.name) == ["Squats", "Rest", "Lunges"])
        #expect(t.segments.map(\.exerciseNumber) == [1, 1, 2])
        #expect(t.firstExerciseStart == 10)
    }

    @Test func gapsBetweenExercisesBecomeRests() {
        let t = WorkoutTimeline(videoID: "abcdefghijk", title: "Gaps", videoLength: 300, usesDumbbells: false, segments: [
            Segment(kind: .work, name: "B", block: "W", exerciseNumber: 0, start: 100, duration: 30),
            Segment(kind: .work, name: "A", block: "W", exerciseNumber: 0, start: 20, duration: 30),
        ])
        #expect(t.segments.map(\.name) == ["A", "Rest", "B"])
        #expect(t.segments[1].start == 50)
        #expect(t.segments[1].duration == 50)
        for (a, b) in zip(t.segments, t.segments.dropFirst()) { #expect(a.end == b.start) }
    }

    @Test func trailingRestIsDropped() {
        let t = WorkoutTimeline(videoID: "abcdefghijk", title: "T", videoLength: 300, usesDumbbells: false, segments: [
            Segment(kind: .work, name: "A", block: "W", exerciseNumber: 0, start: 0, duration: 30),
            Segment(kind: .rest, name: "Rest", block: "W", exerciseNumber: 0, start: 30, duration: 30),
        ])
        #expect(t.segments.count == 1)
    }

    @Test func positionSkipAndBackWorkOnCustomSegments() {
        let t = custom()
        #expect(t.position(at: 60).segment?.kind == .rest)
        #expect(t.position(at: 60).next?.name == "Lunges")
        #expect(t.skipTarget(from: 15) == 50)      // the rest before Lunges
        #expect(t.skipTarget(from: 55) == 70)      // during the rest: Lunges
        #expect(t.backTarget(from: 80) == 70)
    }

    @Test func customTimelinesRoundTripThroughJSON() throws {
        let t = custom()
        let back = try JSONDecoder().decode(WorkoutTimeline.self, from: JSONEncoder().encode(t))
        #expect(back == t)
        #expect(back.segments == t.segments)
    }

    @Test func oldJSONWithoutCustomSegmentsStillDecodes() throws {
        let t = try #require(WorkoutTimeline.bundled("WxAkMuXERBE", bundle: testBundle))
        #expect(t.customSegments == nil)
        #expect(t.exerciseCount == 36)
    }
}

@Suite("Workout store")
struct WorkoutStoreTests {
    @Test func startsWithTheBuiltInWorkouts() {
        let store = makeStore(tempDir())
        #expect(store.all.map(\.videoID) == WorkoutTimeline.bundledIDs)
        #expect(store.timeline("WxAkMuXERBE")?.exerciseCount == 36)
    }

    @Test func savesAndDeletesAnImportedWorkout() {
        let dir = tempDir()
        let store = makeStore(dir)
        store.save(custom())
        #expect(store.all.map(\.videoID) == WorkoutTimeline.bundledIDs + ["abcdefghijk"])
        #expect(makeStore(dir).timeline("abcdefghijk")?.title == "Imported")   // persisted
        store.delete("abcdefghijk")
        #expect(store.timeline("abcdefghijk") == nil)
        #expect(makeStore(dir).timeline("abcdefghijk") == nil)
    }

    @Test func savingAgainReplacesTheWorkout() {
        let store = makeStore(tempDir())
        store.save(custom())
        store.save(custom(title: "Renamed"))
        #expect(store.all.count == WorkoutTimeline.bundledIDs.count + 1)
        #expect(store.timeline("abcdefghijk")?.title == "Renamed")
    }

    @Test func builtInsCanBeDeletedAndRestored() {
        let dir = tempDir()
        let store = makeStore(dir)
        store.delete("cbKkB3POqaY")
        #expect(store.timeline("cbKkB3POqaY") == nil)
        #expect(makeStore(dir).all.map(\.videoID) == WorkoutTimeline.bundledIDs.filter { $0 != "cbKkB3POqaY" })
        #expect(store.hasHiddenOrEditedBuiltIns)
        store.restoreBuiltIns()
        #expect(store.all.map(\.videoID) == WorkoutTimeline.bundledIDs)
        #expect(!store.hasHiddenOrEditedBuiltIns)
    }

    @Test func editingABuiltInIsKeptAndRestoreUndoesIt() {
        let store = makeStore(tempDir())
        store.save(custom("WxAkMuXERBE", title: "My edit"))
        #expect(store.timeline("WxAkMuXERBE")?.title == "My edit")
        #expect(store.all.map(\.videoID) == WorkoutTimeline.bundledIDs)   // stays in its place
        #expect(store.isBuiltIn("WxAkMuXERBE"))
        store.restoreBuiltIns()
        #expect(store.timeline("WxAkMuXERBE")?.exerciseCount == 36)
    }

    @Test func restoringKeepsImportedWorkouts() {
        let store = makeStore(tempDir())
        store.save(custom())
        store.delete("WxAkMuXERBE")
        store.restoreBuiltIns()
        #expect(store.timeline("abcdefghijk") != nil)
    }

    @Test func notifiesOnChange() {
        let store = makeStore(tempDir())
        var count = 0
        store.onChange = { count += 1 }
        store.save(custom())
        store.delete("abcdefghijk")
        store.restoreBuiltIns()
        #expect(count == 3)
    }

    @Test func changingTheExercisesClearsTheirAlwaysSkipList() {
        let skips = SkipStore(defaults: UserDefaults(suiteName: "skips-\(UUID().uuidString)")!)
        let store = WorkoutStore(directory: tempDir(), bundle: testBundle, skips: skips)
        let old = custom()
        store.save(old)
        skips.add(2, videoID: old.videoID)
        store.save(custom(title: "Renamed only"), replacing: old)       // same exercises: list kept
        #expect(skips.skipped(old.videoID) == [2])
        let changed = WorkoutTimeline(videoID: old.videoID, title: "T", videoLength: 300, usesDumbbells: false,
                                      segments: [Segment(kind: .work, name: "Lunges", block: "W", exerciseNumber: 0, start: 0, duration: 30)])
        store.save(changed, replacing: old)
        #expect(skips.skipped(old.videoID).isEmpty)
    }

    @Test func deletingClearsTheAlwaysSkipList() {
        let skips = SkipStore(defaults: UserDefaults(suiteName: "skips-\(UUID().uuidString)")!)
        let store = WorkoutStore(directory: tempDir(), bundle: testBundle, skips: skips)
        store.save(custom())
        skips.add(1, videoID: "abcdefghijk")
        store.delete("abcdefghijk")
        #expect(skips.skipped("abcdefghijk").isEmpty)
    }

    @Test func aNewImportStartsWithNoSkips() {
        let skips = SkipStore(defaults: UserDefaults(suiteName: "skips-\(UUID().uuidString)")!)
        let store = WorkoutStore(directory: tempDir(), bundle: testBundle, skips: skips)
        skips.add(1, videoID: "abcdefghijk")          // left over from before
        store.save(custom(), replacing: nil)
        #expect(skips.skipped("abcdefghijk").isEmpty)
    }

    @Test func restoringAnEditedBuiltInClearsItsSkipsButNotAnUneditedOnes() {
        let skips = SkipStore(defaults: UserDefaults(suiteName: "skips-\(UUID().uuidString)")!)
        let store = WorkoutStore(directory: tempDir(), bundle: testBundle, skips: skips)
        let shipped = store.timeline("WxAkMuXERBE")!
        store.save(custom("WxAkMuXERBE", title: "Edited"), replacing: shipped)
        skips.add(1, videoID: "WxAkMuXERBE")
        skips.add(3, videoID: "cbKkB3POqaY")
        store.restoreBuiltIns()
        #expect(skips.skipped("WxAkMuXERBE").isEmpty)
        #expect(skips.skipped("cbKkB3POqaY") == [3])
    }

    @Test func theWatchCopyMirrorsThePhone() {
        let phone = makeStore(tempDir())
        phone.save(custom())
        phone.delete("cbKkB3POqaY")
        let watch = makeStore(tempDir())
        watch.replaceAll(with: phone.all)
        #expect(watch.all == phone.all)
    }
}

@Suite("Timeline set sync")
struct TimelineSetTests {
    @Test func roundTripsThroughAMessage() throws {
        let set = TimelineSet([custom()])
        let back = try #require(TimelineSet(message: set.merged(into: ["other": 1])))
        #expect(back == set)
    }

    @Test func recognisesItsOwnTransfer() {
        #expect(TimelineSet.isTimelineSet(TimelineSet([custom()]).message))
        #expect(!TimelineSet.isTimelineSet(["skipLists": [:] as [String: [Int]]]))
    }

    @Test func ignoresAMessageWithoutTimelines() {
        #expect(TimelineSet(message: ["skipLists": [:] as [String: [Int]]]) == nil)
    }
}
