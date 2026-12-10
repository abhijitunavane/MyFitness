import Foundation

/// The log as three CSV files (workouts, exercises, body), for the copy kept in a folder the user
/// picks (iCloud Drive › MyFitness), which a small MCP server on the Mac reads for Claude.
enum DataExport {
    static let exercisesHeader = "Date,Time,Workout,Number,Exercise,Avg heart rate,Peak heart rate,Dumbbells (kg),Seconds,Planned seconds"
    static let bodyHeader = "Date,Measurement,Value,Unit"

    static func exercisesCSV(_ records: [WorkoutRecord], calendar: Calendar = .current) -> String {
        let (date, time) = formatters(calendar)
        func whole(_ v: Double?) -> String { v.map { String(Int($0.rounded())) } ?? "" }
        let rows = records.sorted { $0.start < $1.start }.flatMap { r in
            (r.exercises ?? []).map { e in
                [date.string(from: r.start), time.string(from: r.start), quoted(r.title), String(e.exerciseNumber), quoted(e.name),
                 whole(e.averageHeartRate), whole(e.peakHeartRate), e.kg.map(DumbbellWeight.number) ?? "",
                 whole(e.seconds), whole(e.plannedSeconds)].joined(separator: ",")
            }
        }
        return ([exercisesHeader] + rows).joined(separator: "\n") + "\n"
    }

    static func bodyCSV(_ entries: [BodyEntry], calendar: Calendar = .current) -> String {
        let (date, _) = formatters(calendar)
        let rows = entries.sorted { $0.date < $1.date }.map { e in
            [date.string(from: e.date), e.kind.rawValue, e.value.rounded(toPlaces: 1).formatted(.number.grouping(.never).locale(Locale(identifier: "en_US_POSIX"))),
             e.kind.unit].joined(separator: ",")
        }
        return ([bodyHeader] + rows).joined(separator: "\n") + "\n"
    }

    /// Writes workouts.csv, exercises.csv and body.csv into `folder`, each replaced whole.
    static func write(to folder: URL, records: [WorkoutRecord], body: [BodyEntry], calendar: Calendar = .current) throws {
        let files = [("workouts.csv", WorkoutLog.csv(records.sorted { $0.start < $1.start }, calendar: calendar)),
                     ("exercises.csv", exercisesCSV(records, calendar: calendar)),
                     ("body.csv", bodyCSV(body, calendar: calendar))]
        for (name, text) in files {
            try Data(text.utf8).write(to: folder.appendingPathComponent(name), options: .atomic)
        }
    }

    private static func formatters(_ calendar: Calendar) -> (DateFormatter, DateFormatter) {
        func make(_ format: String) -> DateFormatter {
            let f = DateFormatter()
            f.calendar = calendar
            f.timeZone = calendar.timeZone
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = format
            return f
        }
        return (make("yyyy-MM-dd"), make("HH:mm"))
    }

    private static func quoted(_ field: String) -> String {
        guard field.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" }) else { return field }
        return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}
