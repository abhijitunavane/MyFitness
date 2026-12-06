import Foundation
import Testing

private func day(_ d: Int, month: Int = 12, hour: Int = 9) -> Date {
    Calendar.current.date(from: DateComponents(year: 2026, month: month, day: d, hour: hour))!
}

private func record(_ d: Int, video: String? = "cbKkB3POqaY", minutes: Double = 28, kcal: Double? = nil,
                    hr: Double? = nil, kg: Double? = nil, done: Int? = nil) -> WorkoutRecord {
    WorkoutRecord(id: UUID(), kind: video == nil ? .walk : .video, videoID: video, title: "W", start: day(d),
                  duration: minutes * 60, exercisesDone: done, exerciseCount: nil, activeEnergy: kcal,
                  averageHeartRate: hr, dumbbellKg: kg)
}

@Suite("Heart rate per video")
struct HeartRateTrendTests {
    @Test func listsAverageHeartRateForOneVideoInDateOrder() {
        let records = [record(9, hr: 150), record(2, hr: 160), record(5, hr: nil), record(7, video: "WxAkMuXERBE", hr: 140)]
        let points = Insights.heartRateTrend(records, videoID: "cbKkB3POqaY")
        #expect(points.map(\.bpm) == [160, 150])
        #expect(points.first?.date == day(2))
    }

    @Test func videosNeedTwoWorkoutsWithHeartRate() {
        let records = [record(1, hr: 150), record(2, hr: 148), record(3, video: "WxAkMuXERBE", hr: 140)]
        #expect(Insights.videosWithHeartRateTrend(records) == ["cbKkB3POqaY"])
    }

    @Test func changeComparesTheFirstAndLatestFew() {
        let points = [160.0, 158, 156, 150, 148, 146].enumerated().map { Insights.HeartRatePoint(date: day($0.offset + 1), bpm: $0.element) }
        #expect(Insights.heartRateChange(points) == -10)      // (150+148+146)/3 - (160+158+156)/3
        #expect(Insights.heartRateChange(Array(points.prefix(1))) == nil)
        #expect(Insights.heartRateChange(Array(points.prefix(2))) == -2)
    }
}

@Suite("Personal records")
struct PersonalRecordTests {
    @Test func findsTheBestOfEach() {
        let records = [
            record(1, minutes: 30, kcal: 250, kg: 3, done: 30),
            record(3, minutes: 45, kcal: 300, done: 37),
            record(5, video: "WxAkMuXERBE", minutes: 34, kcal: 280, kg: 5, done: 36),
            record(8, video: "WxAkMuXERBE", minutes: 34, kcal: 270, kg: 4),
            record(6, video: nil, minutes: 60, kcal: 200),
        ]
        let best = Insights.personalRecords(records)
        #expect(best.mostCalories?.activeEnergy == 300)
        #expect(best.longest?.duration == 2700)                         // walks don't count
        #expect(best.mostExercises?.exercisesDone == 37)
        #expect(best.heaviest.map(\.kg) == [5, 3])                        // heaviest first
        #expect(best.heaviest.first?.videoID == "WxAkMuXERBE")
        #expect(best.heaviest.first?.date == day(5))
    }

    @Test func emptyHistoryHasNoRecords() {
        let best = Insights.personalRecords([])
        #expect(best.mostCalories == nil)
        #expect(best.heaviest.isEmpty)
        #expect(best.isEmpty)
    }

    @Test func aNewRecordIsNoticed() {
        let old = [record(1, kcal: 250), record(2, kcal: 260)]
        let new = record(3, kcal: 270)
        #expect(Insights.newRecords(for: new, history: old) == [.mostCalories])
        #expect(Insights.newRecords(for: record(4, kcal: 100), history: old).isEmpty)
        #expect(Insights.newRecords(for: record(5, kcal: 300), history: []).isEmpty)   // the first isn't a "record"
    }

    @Test func onlyEarlierWorkoutsCount() {
        let first = record(1, kcal: 300)
        let later = record(9, kcal: 200)
        #expect(Insights.newRecords(for: first, history: [first, later]).isEmpty)
    }

    @Test func heavierDumbbellsOnTheSameVideoAndLongerVideoWorkouts() {
        let old = [record(1, minutes: 28, kg: 4), record(2, video: "WxAkMuXERBE", minutes: 34, kg: 6),
                   record(3, video: nil, minutes: 60)]
        #expect(Insights.newRecords(for: record(4, minutes: 35, kg: 5), history: old) == [.heaviest, .longest])
        #expect(Insights.newRecords(for: record(5, minutes: 20, kg: 4), history: old).isEmpty)
        #expect(Insights.newRecords(for: record(6, video: nil, minutes: 90), history: old).isEmpty)   // a walk
    }
}

@Suite("Body log")
struct BodyLogTests {
    private func tempFile() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("body-\(UUID().uuidString).json")
    }

    @Test func keepsEntriesInDateOrderAndPersists() {
        let url = tempFile()
        let log = BodyLog(fileURL: url)
        log.add(BodyEntry(kind: .weight, date: day(5), value: 80))
        log.add(BodyEntry(kind: .weight, date: day(1), value: 81))
        log.add(BodyEntry(kind: .waist, date: day(1), value: 92))
        #expect(log.entries(.weight).map(\.value) == [81, 80])
        #expect(BodyLog(fileURL: url).entries(.waist).map(\.value) == [92])
    }

    @Test func deletes() {
        let log = BodyLog(fileURL: tempFile())
        let e = BodyEntry(kind: .weight, date: day(1), value: 80)
        log.add(e)
        log.delete(e.id)
        #expect(log.entries(.weight).isEmpty)
    }

    @Test func sevenDayAverageUsesTheLastWeek() {
        let entries = [BodyEntry(kind: .weight, date: day(1), value: 90),
                       BodyEntry(kind: .weight, date: day(8), value: 82),
                       BodyEntry(kind: .weight, date: day(10), value: 80),
                       BodyEntry(kind: .weight, date: day(14), value: 78)]
        #expect(BodyStats.sevenDayAverage(entries, on: day(14, hour: 20)) == 80)    // 8th is 6 days before the 14th
        #expect(BodyStats.sevenDayAverage(entries, on: day(30)) == nil)
    }

    @Test func changeSinceTheFirstEntry() {
        let entries = [BodyEntry(kind: .waist, date: day(1), value: 95),
                       BodyEntry(kind: .waist, date: day(20), value: 91.5)]
        #expect(BodyStats.change(entries) == -3.5)
        #expect(BodyStats.change(Array(entries.prefix(1))) == nil)
    }

    @Test func mergesHealthSamplesWithoutDuplicates() {
        let log = BodyLog(fileURL: tempFile())
        let ours = UUID()
        var mine = BodyEntry(kind: .weight, date: day(2), value: 80)
        mine.healthID = ours
        log.add(mine)
        let theirs = UUID()
        log.mergeHealthSamples([
            BodyEntry.HealthSample(id: ours, kind: .weight, date: day(2), value: 80),        // already have it
            BodyEntry.HealthSample(id: theirs, kind: .weight, date: day(3), value: 79.5),    // from a smart scale
        ])
        #expect(log.entries(.weight).map(\.value) == [80, 79.5])
        log.mergeHealthSamples([BodyEntry.HealthSample(id: theirs, kind: .weight, date: day(3), value: 79.5)])
        #expect(log.entries(.weight).count == 2)
    }

    @Test func aDeletedHealthSampleStaysDeleted() {
        let url = tempFile()
        let log = BodyLog(fileURL: url)
        let scale = BodyEntry.HealthSample(id: UUID(), kind: .weight, date: day(3), value: 79.5)
        log.mergeHealthSamples([scale])
        log.delete(try! #require(log.entries(.weight).first).id)
        log.mergeHealthSamples([scale])
        #expect(log.entries(.weight).isEmpty)
        BodyLog(fileURL: url).mergeHealthSamples([scale])
        #expect(BodyLog(fileURL: url).entries(.weight).isEmpty)
    }

    @Test func readsTheOldFileFormat() throws {
        let url = tempFile()
        try JSONEncoder().encode([BodyEntry(kind: .waist, date: day(1), value: 90)]).write(to: url)
        #expect(BodyLog(fileURL: url).entries(.waist).map(\.value) == [90])
    }

    @Test func linksAnEntryToItsHealthSample() {
        let log = BodyLog(fileURL: tempFile())
        let e = BodyEntry(kind: .waist, date: day(2), value: 90)
        log.add(e)
        let hid = UUID()
        log.setHealthID(hid, for: e.id)
        #expect(log.entries(.waist).first?.healthID == hid)
    }
}
