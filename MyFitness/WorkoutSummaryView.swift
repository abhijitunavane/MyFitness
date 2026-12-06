import SwiftUI

/// Shown after a video workout: what was done, and the dumbbell weight used.
/// Calories and heart rate fill in when the watch's record arrives.
struct WorkoutSummaryView: View {
    let id: UUID
    let usesDumbbells: Bool
    @ObservedObject private var log = WorkoutLog.shared
    @State private var kg: Double?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            if let record = log.record(id) {
                content(record)
            } else {
                Text("This workout wasn't logged.").foregroundStyle(Theme.muted)
            }
        }
        .preferredColorScheme(.dark)
        .presentationDetents([.medium, .large])
    }

    private func content(_ record: WorkoutRecord) -> some View {
        List {
            Section {
                row("Time", (record.duration).clockString)
                if let done = record.exercisesDone, let total = record.exerciseCount {
                    row("Exercises", "\(done) of \(total)")
                }
                row("Active kcal", record.activeEnergy.map { "\(Int($0.rounded()))" } ?? "--", color: Theme.energy)
                row("Avg heart rate", record.averageHeartRate.map { "\(Int($0.rounded())) bpm" } ?? "--", color: Theme.heart)
            } footer: {
                if record.activeEnergy == nil { Text("Calories and heart rate come from the watch.") }
            }
            let records = Insights.newRecords(for: withChosenWeight(record), history: log.records)
            if !records.isEmpty {
                Section {
                    Label(recordText(records), systemImage: "trophy.fill").foregroundStyle(Theme.work)
                }
            }
            if usesDumbbells {
                Section("Dumbbells") {
                    let value = kg ?? suggestedKg(record)
                    Stepper(value: Binding(get: { value }, set: { kg = DumbbellWeight.clamped($0) }),
                            in: 0...DumbbellWeight.maximum, step: DumbbellWeight.step) {
                        Text(DumbbellWeight.text(value)).font(.title3.bold()).monospacedDigit()
                    }
                }
            }
        }
        .navigationTitle(record.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) { ShareWorkoutButton(record: withChosenWeight(record)) }
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") {
                    if usesDumbbells { log.setDumbbellKg(kg ?? suggestedKg(record), for: id) }
                    dismiss()
                }
            }
        }
    }

    /// The workout with the weight on the stepper, so a heavier one shows as a record before Done.
    private func withChosenWeight(_ record: WorkoutRecord) -> WorkoutRecord {
        var r = record
        if usesDumbbells { r.dumbbellKg = kg ?? suggestedKg(record) }
        return r
    }

    private func recordText(_ kinds: Set<Insights.RecordKind>) -> String {
        let names = [(Insights.RecordKind.mostCalories, "most calories"), (.longest, "longest workout"),
                     (.mostExercises, "most exercises"), (.heaviest, "heaviest dumbbells")]
            .filter { kinds.contains($0.0) }.map(\.1)
        return "New record: " + ListFormatter.localizedString(byJoining: names)
    }

    /// The weight already logged for this workout (from the watch), else the last one used for the video,
    /// else the program's suggestion for this week.
    private func suggestedKg(_ record: WorkoutRecord) -> Double {
        record.dumbbellKg ?? record.videoID.flatMap(log.lastDumbbellKg) ?? Program.current.suggestedKg(on: record.start)
    }

    private func row(_ label: String, _ value: String, color: Color = .white) -> some View {
        HStack {
            Text(label)
            Spacer()
            Text(value).monospacedDigit().foregroundStyle(color)
        }
    }
}
