import CoreGraphics
import Foundation
import Testing

private final class BodyArtToken {}
private let bundle = Bundle(for: BodyArtToken.self)

private func art() throws -> BodyArt { try #require(BodyArt.bundled(bundle: bundle), "missing BodyArt.json") }

private var calendar: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "Asia/Kolkata")!
    return c
}()

private func day(_ d: Int, month: Int = 12) -> Date {
    calendar.date(from: DateComponents(year: 2026, month: month, day: d, hour: 8))!
}

@Suite("Body shape")
struct BodyShapeTests {
    @Test func bmi22WithNoWaistIsTheReference() {
        #expect(BodyShape(bmi: 22, waistToHeight: nil) == .reference)
    }

    @Test func buildFollowsBMI() {
        #expect(BodyShape(bmi: 17, waistToHeight: nil).build == -0.5)
        #expect(abs(BodyShape(bmi: 19, waistToHeight: nil).build - -0.3) < 1e-9)
        #expect(BodyShape(bmi: 37, waistToHeight: nil).build == 1)
        #expect(BodyShape(bmi: 45, waistToHeight: nil).build == 1, "clamped")
        #expect(BodyShape(bmi: 12, waistToHeight: nil).build == -0.5, "clamped")
    }

    @Test func buildRisesWithBMI() {
        var last = -Double.infinity
        for bmi in stride(from: 15.0, through: 42, by: 0.5) {
            let b = BodyShape(bmi: bmi, waistToHeight: nil).build
            #expect(b >= last)
            last = b
        }
    }

    @Test func bellyFromTheWaist() {
        // 94 cm on 175 cm.
        let s = BodyShape(bmi: 27.4, waistToHeight: 94.0 / 175)
        #expect(abs(s.belly - 0.4357) < 0.001)
        #expect(BodyShape(bmi: 22, waistToHeight: 0.40).belly == 0)
        #expect(BodyShape(bmi: 22, waistToHeight: 0.70).belly == 1)
    }

    @Test func withoutAWaistTheBellyFollowsTheBuild() {
        #expect(BodyShape(bmi: 20, waistToHeight: nil).belly == 0)
        #expect(BodyShape(bmi: 30, waistToHeight: nil).belly > 0)
    }

    @Test func shapeOnADayUsesTheNearestWeightAndARecentWaist() {
        let entries = [BodyEntry(kind: .weight, date: day(1), value: 88),
                       BodyEntry(kind: .weight, date: day(9), value: 84),
                       BodyEntry(kind: .waist, date: day(2, month: 10), value: 100)]
        // The waist is over 30 days old on 10 Dec: ignored.
        let s = BodyShape.on(day(10), entries: entries, heightCm: 175)
        #expect(s == BodyShape(bmi: BMI.value(weightKg: 84, heightCm: 175), waistToHeight: nil))
        let early = BodyShape.on(day(2), entries: entries, heightCm: 175)
        #expect(early == BodyShape(bmi: BMI.value(weightKg: 88, heightCm: 175), waistToHeight: nil))
    }

    @Test func noWeightWithinTwoWeeksGivesNoShape() {
        let entries = [BodyEntry(kind: .weight, date: day(1), value: 88)]
        #expect(BodyShape.on(day(20), entries: entries, heightCm: 175) == nil)
        #expect(BodyShape.on(day(2), entries: entries, heightCm: nil) == nil)
    }

    /// Before → now needs two weights at least 14 days apart.
    @Test func beforeAndNow() {
        let close = [BodyEntry(kind: .weight, date: day(1), value: 88), BodyEntry(kind: .weight, date: day(10), value: 87)]
        #expect(BodyShape.beforeDate(entries: close) == nil)
        let apart = close + [BodyEntry(kind: .weight, date: day(20), value: 85)]
        #expect(BodyShape.beforeDate(entries: apart) == day(1))
    }
}

@Suite("Body art")
struct BodyArtTests {
    @Test func everyMuscleHasARegionForBothBodies() throws {
        let a = try art()
        for sex in BodySex.allCases {
            let drawn = Set((a.regions(sex, .front) + a.regions(sex, .back)).map(\.muscle))
            #expect(drawn == Set(MuscleID.allCases), "\(sex)")
        }
    }

    @Test func theReferenceShapeIsNotWarped() throws {
        let a = try art()
        for part in a.silhouette {
            #expect(a.warp(part.points, group: part.group, sex: .male, shape: .reference) == part.points)
        }
    }

    @Test func everyPointStaysOnTheCanvasAtTheExtremes() throws {
        let a = try art()
        for sex in BodySex.allCases {
            for shape in [BodyShape(build: -0.5, belly: 0), BodyShape(build: 1, belly: 1)] {
                for part in a.silhouette {
                    for p in a.warp(part.points, group: part.group, sex: sex, shape: shape) {
                        #expect(p.x >= 0 && p.x <= a.size.width && p.y >= 0 && p.y <= a.size.height, "\(sex) \(p)")
                    }
                }
            }
        }
    }

    /// A heavier build is wider at the belly than a lighter one.
    @Test func heavierIsWider() throws {
        let a = try art()
        let torso = try #require(a.silhouette.first { $0.points.count == 20 })
        func width(_ s: BodyShape) -> CGFloat {
            let xs = a.warp(torso.points, group: torso.group, sex: .male, shape: s).map(\.x)
            return (xs.max() ?? 0) - (xs.min() ?? 0)
        }
        #expect(width(BodyShape(build: 0.8, belly: 0.6)) > width(.reference))
        #expect(width(BodyShape(build: -0.4, belly: 0)) < width(.reference))
    }

    @Test func smoothPathPassesThroughEveryPoint() throws {
        let pts = [CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 0), CGPoint(x: 10, y: 10), CGPoint(x: 5, y: 15), CGPoint(x: 0, y: 10)]
        let path = BodyArt.smoothPath(pts)
        for p in pts { #expect(path.contains(CGPoint(x: p.x * 0.9 + 5 * 0.1, y: p.y * 0.9 + 7 * 0.1))) }
        #expect(!path.isEmpty)
    }
}
