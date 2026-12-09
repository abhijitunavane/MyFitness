import Foundation
import Testing

@Suite("Year heatmap")
struct YearHeatmapTests {
    private var cal: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Kolkata")!
        c.firstWeekday = 1
        return c
    }
    private func date(_ m: Int, _ d: Int, _ y: Int = 2026, hour: Int = 9) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: d, hour: hour))!
    }
    private func record(_ date: Date, kind: WorkoutRecord.Kind = .video) -> WorkoutRecord {
        WorkoutRecord(id: UUID(), kind: kind, videoID: nil, title: "T", start: date, duration: 1800,
                      exercisesDone: nil, exerciseCount: nil, activeEnergy: nil, averageHeartRate: nil, dumbbellKg: nil)
    }

    @Test func fiftyThreeMondayFirstWeeksEndingThisWeek() {
        let weeks = Insights.yearGrid([], today: date(12, 9), calendar: cal)   // Wed 9 Dec 2026
        #expect(weeks.count == 53)
        #expect(weeks.allSatisfy { $0.count == 7 })
        #expect(cal.component(.weekday, from: weeks[0][0].date) == 2)       // Monday, whatever the locale
        #expect(cal.isDate(weeks[52][0].date, inSameDayAs: date(12, 7)))
        #expect(weeks[52][2].level == .none)                                // today, nothing yet
        #expect(weeks[52][3].level == .future)
    }

    @Test func aWorkoutBeatsAWalkOnTheSameDay() {
        let records = [record(date(12, 8, hour: 7), kind: .walk), record(date(12, 8, hour: 18)), record(date(12, 5), kind: .walk)]
        let weeks = Insights.yearGrid(records, today: date(12, 9), calendar: cal)
        #expect(weeks[52][1].level == .workout)                              // Tue 8 Dec
        #expect(weeks[51][5].level == .walk)                                 // Sat 5 Dec
        #expect(weeks[52][1].count == 2)
    }

    @Test func countsWorkoutsInTheYearShown() {
        let records = [record(date(12, 8)), record(date(1, 2)), record(date(12, 1, 2025))]
        #expect(Insights.workoutsInYearGrid(Insights.yearGrid(records, today: date(12, 9), calendar: cal)) == 2)
    }
}
