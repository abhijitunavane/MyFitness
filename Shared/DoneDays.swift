import Foundation

/// The days a workout was finished on the watch, kept in the App Group so the watch-face
/// complication can show "Done" instead of today's plan.
struct DoneDays {
    private static let key = "doneDays"
    private static let keep = 14
    let defaults: UserDefaults

    /// The App Group's defaults (shared with the complication), else the app's own.
    static var shared: DoneDays { DoneDays(defaults: UserDefaults(suiteName: PlanSettings.appGroup) ?? .standard) }

    /// Day keys, "2026-12-09", oldest first.
    var days: [String] { defaults.stringArray(forKey: Self.key) ?? [] }

    func markDone(_ date: Date, calendar: Calendar = .current) {
        let key = Self.dayKey(date, calendar: calendar)
        var all = days.filter { $0 != key }
        all.append(key)
        all.sort()
        defaults.set(Array(all.suffix(Self.keep)), forKey: Self.key)
    }

    func isDone(on date: Date, calendar: Calendar = .current) -> Bool {
        days.contains(Self.dayKey(date, calendar: calendar))
    }

    /// The complication's last line once today is done; nil while it isn't.
    static func complicationLine(done: Bool, tomorrow: String) -> String? {
        done ? "Done · Tomorrow: \(tomorrow)" : nil
    }

    private static func dayKey(_ date: Date, calendar: Calendar) -> String {
        let p = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", p.year ?? 0, p.month ?? 0, p.day ?? 0)
    }
}

/// Ends a video workout on the watch once the video has reached its end, after a short wait so
/// the "done" cue plays first. Going back from the end starts the wait again.
struct FinishedWorkoutEnder {
    let grace: TimeInterval
    private var finishedSince: Date?
    private var fired = false

    init(grace: TimeInterval) { self.grace = grace }

    mutating func shouldEnd(finished: Bool, at now: Date) -> Bool {
        guard finished else {
            finishedSince = nil
            fired = false
            return false
        }
        let since = finishedSince ?? now
        finishedSince = since
        guard !fired, now.timeIntervalSince(since) >= grace else { return false }
        fired = true
        return true
    }
}
