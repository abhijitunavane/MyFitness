import Foundation
import Testing

@Suite("CSV copy for Claude")
struct DataExportTests {
    private var cal: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Kolkata")!
        return c
    }
    private var start: Date { cal.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 7, minute: 5))! }

    @Test func oneRowPerExercise() {
        var r = WorkoutRecord(id: UUID(), kind: .video, videoID: "WxAkMuXERBE", title: "Standing HIIT, weights", start: start,
                              duration: 2000, exercisesDone: 2, exerciseCount: 36, activeEnergy: nil, averageHeartRate: nil, dumbbellKg: 5)
        r.exercises = [ExerciseResult(name: "Squat + Pulse", exerciseNumber: 1, averageHeartRate: 140.4, peakHeartRate: 151, kg: 5,
                                      seconds: 48, plannedSeconds: 50),
                       ExerciseResult(name: "Front Kicks", exerciseNumber: 4, kg: 0)]
        let lines = DataExport.exercisesCSV([r], calendar: cal).split(separator: "\n").map(String.init)
        #expect(lines == [
            "Date,Time,Workout,Number,Exercise,Avg heart rate,Peak heart rate,Dumbbells (kg),Seconds,Planned seconds",
            #"2026-12-09,07:05,"Standing HIIT, weights",1,Squat + Pulse,140,151,5,48,50"#,
            #"2026-12-09,07:05,"Standing HIIT, weights",4,Front Kicks,,,0,,"#,
        ])
    }

    @Test func bodyEntriesOldestFirst() {
        let later = start.addingTimeInterval(86_400)
        let csv = DataExport.bodyCSV([BodyEntry(kind: .waist, date: later, value: 92), BodyEntry(kind: .weight, date: start, value: 84.25)],
                                     calendar: cal)
        #expect(csv == "Date,Measurement,Value,Unit\n2026-12-09,weight,84.3,kg\n2026-12-10,waist,92,cm\n")
    }

    @Test func writesTheThreeFilesIntoTheFolder() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("export-\(UUID())")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try DataExport.write(to: dir, records: [], body: [], calendar: cal)
        let names = try FileManager.default.contentsOfDirectory(atPath: dir.path).sorted()
        #expect(names == ["body.csv", "exercises.csv", "workouts.csv"])
        #expect(try String(contentsOf: dir.appendingPathComponent("workouts.csv"), encoding: .utf8).hasPrefix("Date,Time,Workout"))
    }
}
