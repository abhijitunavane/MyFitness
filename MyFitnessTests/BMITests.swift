import Foundation
import Testing

@Suite("BMI")
struct BMITests {
    @Test func bmiIsWeightOverHeightSquared() {
        #expect(BMI.value(weightKg: 84, heightCm: 175) == 27.4)
        #expect(BMI.value(weightKg: 70, heightCm: 180) == 21.6)
    }

    @Test func whoCategories() {
        #expect(BMI.Category(18.4) == .under)
        #expect(BMI.Category(18.5) == .healthy)
        #expect(BMI.Category(24.9) == .healthy)
        #expect(BMI.Category(25) == .over)
        #expect(BMI.Category(29.9) == .over)
        #expect(BMI.Category(30) == .obese)
        #expect(BMI.Category.over.title == "Overweight")
        #expect(BMI.Category.healthy.title == "Healthy")
        #expect(BMI.Category.under.title == "Underweight")
        #expect(BMI.Category.obese.title == "Obese")
    }

    @Test func healthyWeightRangeForAHeight() {
        let range = BMI.healthyWeight(heightCm: 175)
        #expect(range.lowerBound == 56.7)
        #expect(range.upperBound == 76.3)
    }

    /// Positive: kg to lose to reach the range; negative: kg to gain; nil inside it.
    @Test func kilosToTheHealthyRange() {
        #expect(BMI.toHealthy(weightKg: 84, heightCm: 175) == 7.7)
        #expect(BMI.toHealthy(weightKg: 50, heightCm: 175) == -6.7)
        #expect(BMI.toHealthy(weightKg: 70, heightCm: 175) == nil)
    }

    /// The category and "kg to go" both follow the BMI as shown (to one decimal).
    @Test func edgesAgreeWithTheShownNumber() {
        #expect(BMI.value(weightKg: 76.4, heightCm: 175) == 24.9)
        #expect(BMI.toHealthy(weightKg: 76.4, heightCm: 175) == nil)
        #expect(BMI.value(weightKg: 56.6, heightCm: 175) == 18.5)
        #expect(BMI.toHealthy(weightKg: 56.6, heightCm: 175) == nil)
        #expect(BMI.Category(BMI.value(weightKg: 76.6, heightCm: 175)) == .over)
        #expect(BMI.toHealthy(weightKg: 76.6, heightCm: 175) == 0.3)
    }

    @Test func changeSinceTheFirstWeight() {
        let d = Date(timeIntervalSince1970: 1_800_000_000)
        let entries = [BodyEntry(kind: .weight, date: d, value: 85.6),
                       BodyEntry(kind: .weight, date: d.addingTimeInterval(86_400 * 7), value: 84)]
        #expect(BMI.change(entries, heightCm: 175) == -0.5)
        #expect(BMI.change(Array(entries.prefix(1)), heightCm: 175) == nil)
    }

    @Test func heightIsHeldBetween100And250Cm() {
        #expect(BMI.heightRange.contains(175))
        #expect(!BMI.heightRange.contains(99))
        #expect(!BMI.heightRange.contains(251))
    }

    @Test func bodyLogKeepsTheHeight() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("body-\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let log = BodyLog(fileURL: url)
        #expect(log.heightCm == nil)
        log.setHeight(175)
        #expect(BodyLog(fileURL: url).heightCm == 175)
        log.setHeight(20)   // out of range: ignored
        #expect(BodyLog(fileURL: url).heightCm == 175)
    }

    /// Health's height only replaces one typed here if it was measured later, so a failed save
    /// to Health (or a read that started before Save) never undoes your edit.
    @Test func healthHeightOnlyWinsWhenNewer() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("body-\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let log = BodyLog(fileURL: url)
        let typed = Date(timeIntervalSince1970: 1_800_000_000)
        log.mergeHealthHeight(180, measuredAt: typed.addingTimeInterval(-3600))   // nothing typed yet: taken
        #expect(log.heightCm == 180)
        log.setHeight(175, at: typed)
        log.mergeHealthHeight(180, measuredAt: typed.addingTimeInterval(-60))      // older: ignored
        #expect(log.heightCm == 175)
        log.mergeHealthHeight(176, measuredAt: typed.addingTimeInterval(60))       // newer: taken
        #expect(log.heightCm == 176)
        #expect(BodyLog(fileURL: url).heightCm == 176)
    }

    @Test func anOlderBodyFileWithoutAHeightStillLoads() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("body-\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let entry = BodyEntry(kind: .weight, date: Date(), value: 84)
        let old = "{\"entries\":[\(String(data: try JSONEncoder().encode(entry), encoding: .utf8)!)],\"dismissed\":[]}"
        try old.write(to: url, atomically: true, encoding: .utf8)
        let log = BodyLog(fileURL: url)
        #expect(log.all.count == 1)
        #expect(log.heightCm == nil)
    }
}
