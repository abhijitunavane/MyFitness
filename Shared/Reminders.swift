import Foundation

/// When the daily reminder goes off.
struct ReminderTime: Equatable, Codable {
    var hour: Int
    var minute: Int
    static let standard = ReminderTime(hour: 7, minute: 0)
}

/// A reminder for one day's planned workout.
struct Reminder: Equatable {
    let id: String
    let date: Date
    let title: String
    let body: String
}

/// Works out which reminders to schedule: one per planned day for the next `days` days, at the
/// chosen time, skipping rest days and days already done. Re-run whenever the app opens or a
/// workout is logged (individual notifications, so each can name the day's workout and weight).
enum Reminders {
    static let idPrefix = "workout-reminder."
    static let days = 14

    static func plan(program: Program, records: [WorkoutRecord], now: Date, days: Int = days,
                     time: ReminderTime, bundle: Bundle = .main) -> [Reminder] {
        let cal = program.calendar
        let doneDays = Set(records.map { cal.startOfDay(for: $0.start) })
        let today = cal.startOfDay(for: now)
        return (0..<days).compactMap { offset in
            guard let day = cal.date(byAdding: .day, value: offset, to: today),
                  let fireAt = cal.date(bySettingHour: time.hour, minute: time.minute, second: 0, of: day),
                  fireAt > now, !doneDays.contains(day) else { return nil }
            let plan = program.plan(on: day)
            guard !plan.isRestDay else { return nil }
            return Reminder(id: idPrefix + day.formatted(.iso8601.year().month().day()),
                            date: fireAt, title: "Today: \(plan.title)", body: body(plan, program: program, day: day, bundle: bundle))
        }
    }

    private static func body(_ plan: PlannedWorkout, program: Program, day: Date, bundle: Bundle) -> String {
        var parts: [String] = []
        switch plan {
        case .video(let id):
            if WorkoutTimeline.bundled(id, bundle: bundle)?.usesDumbbells == true {
                parts.append("Dumbbells: \(DumbbellWeight.text(program.suggestedKg(on: day))).")
            } else {
                parts.append("Bodyweight, no equipment.")
            }
        case .briskWalk: parts.append("45–60 minutes. Start it on your watch.")
        case .easyWalkOrRest: break
        }
        if program.isLighterWeek(on: day) { parts.append("Lighter week: go a little easier.") }
        return parts.joined(separator: " ")
    }
}

extension Program {
    /// One or two sentences about today, for Siri.
    func todaySummary(on date: Date, records: [WorkoutRecord], bundle: Bundle = .main) -> String {
        let plan = plan(on: date)
        let done = records.contains { calendar.isDate($0.start, inSameDayAs: date) }
        if done { return "Done for today. Nice work." }
        var text: String
        switch plan {
        case .video(let id):
            text = "Today is \(plan.title)."
            if WorkoutTimeline.bundled(id, bundle: bundle)?.usesDumbbells == true {
                text += " Use \(DumbbellWeight.text(suggestedKg(on: date))) dumbbells."
            }
        case .briskWalk: text = "Today is a brisk walk, 45 to 60 minutes. Start it on your watch."
        case .easyWalkOrRest: text = "Today is an easy walk and a stretch, or rest."
        }
        if isLighterWeek(on: date), !plan.isRestDay { text += " It's a lighter week, so go a little easier." }
        return text
    }
}
