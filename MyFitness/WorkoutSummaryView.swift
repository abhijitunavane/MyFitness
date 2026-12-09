import SwiftUI

/// Shown after a video workout: what was done, and the dumbbell weight used.
/// Calories and heart rate fill in when the watch's record arrives.
struct WorkoutSummaryView: View {
    let id: UUID
    let usesDumbbells: Bool
    @ObservedObject private var log = WorkoutLog.shared
    @State private var kg: Double?
    /// Each exercise's weight; nil until the screen fills it in from last time.
    @State private var weights: [ExerciseResult]?
    /// Exercises done without dumbbells (0 kg last time): "Same for all" leaves them alone.
    @State private var noWeight: Set<Int> = []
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
            if let pr = phaseRecord(record) {
                Section {
                    Label(pr, systemImage: "trophy.fill").foregroundStyle(Theme.work)
                }
            }
            let hardest = record.hardestMoves()
            if !hardest.isEmpty {
                Section {
                    ForEach(hardest, id: \.exerciseNumber) { HardestMoveRow(name: $0.name, average: $0.averageHeartRate, peak: $0.peakHeartRate) }
                } header: {
                    Text("Hardest moves")
                } footer: {
                    Text("Peak and average heart rate while each exercise was on.")
                }
            }
            if usesDumbbells {
                Section {
                    let value = kg ?? suggestedKg(record)
                    Stepper(value: Binding(get: { value }, set: { setAll(DumbbellWeight.clamped($0)) }),
                            in: DumbbellWeight.step...DumbbellWeight.maximum, step: DumbbellWeight.step) {
                        VStack(alignment: .leading) {
                            Text(DumbbellWeight.text(value)).font(.title3.bold()).monospacedDigit()
                            Text("Same for all").font(.caption).foregroundStyle(Theme.muted)
                        }
                    }
                } header: {
                    Text("Dumbbells")
                }
                if let weights {
                    Section {
                        ForEach(weights.indices, id: \.self) { i in exerciseRow(i, record: record) }
                    } header: {
                        Text("Per exercise")
                    } footer: {
                        Text("Filled in from last time on this video. 0 kg: done without dumbbells. PR: above this phase of the plan and heavier than ever before.")
                    }
                }
            }
        }
        .onAppear { fillWeights(record) }
        .navigationTitle(record.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) { ShareWorkoutButton(record: withChosenWeight(record)) }
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") {
                    if usesDumbbells {
                        log.setDumbbellKg(chosenKg(record), for: id)
                        if let weights {
                            log.setExerciseWeights(ExerciseWeights.toSave(weights, done: log.record(id)?.exercises), for: id)
                        }
                    }
                    dismiss()
                }
            }
        }
    }

    /// The workout with the weight on the stepper, so a heavier one shows as a record before Done.
    private func withChosenWeight(_ record: WorkoutRecord) -> WorkoutRecord {
        var r = record
        if usesDumbbells {
            r.dumbbellKg = chosenKg(record)
            if let weights { r.exercises = ExerciseResult.merge(r.exercises, ExerciseWeights.toSave(weights, done: r.exercises)) }
        }
        return r
    }

    /// The workout's weight: the one used most across exercises, else the "Same for all" stepper.
    private func chosenKg(_ record: WorkoutRecord) -> Double {
        weights.flatMap(ExerciseWeights.mostUsed) ?? kg ?? suggestedKg(record)
    }

    private func fillWeights(_ record: WorkoutRecord) {
        guard usesDumbbells, weights == nil, let videoID = record.videoID,
              let timeline = WorkoutTimeline.find(videoID) else { return }
        let list = ExerciseWeights.initial(timeline, last: log.lastExerciseKg(videoID: videoID), fallback: suggestedKg(record),
                                           skipping: SkipStore.shared.skipped(videoID))
        noWeight = Set(list.filter { $0.kg == 0 }.map(\.exerciseNumber))
        weights = list
    }

    private func setAll(_ value: Double) {
        kg = value
        weights = weights.map { ExerciseWeights.setAll($0, to: value, keepingAtZero: noWeight) }
    }

    private func exerciseRow(_ i: Int, record: WorkoutRecord) -> some View {
        let e = weights?[i] ?? ExerciseResult(name: "", exerciseNumber: 0)
        let value = e.kg ?? 0
        return Stepper(value: Binding(get: { value }, set: { v in
            let kg = DumbbellWeight.clamped(v)
            weights?[i].kg = kg
            if kg == 0 { noWeight.insert(e.exerciseNumber) } else { noWeight.remove(e.exerciseNumber) }
        }),
                       in: 0...DumbbellWeight.maximum, step: DumbbellWeight.step) {
            HStack {
                Text(e.name).lineLimit(2)
                if Insights.isNewPR(kg: value, exercise: e.name, on: record.start, history: log.records, program: Program.current) {
                    Text("PR").font(.caption2.bold()).foregroundStyle(.black)
                        .padding(.horizontal, 5).padding(.vertical, 2).background(Theme.work, in: RoundedRectangle(cornerRadius: 5))
                }
                Spacer()
                Text(value == 0 ? "None" : DumbbellWeight.text(value)).monospacedDigit().foregroundStyle(Theme.muted)
            }
        }
    }

    /// "New PR: 6 kg Goblet Squat, above this phase's 5 kg"
    private func phaseRecord(_ record: WorkoutRecord) -> String? {
        let program = Program.current
        let top = program.phaseTopKg(on: record.start)
        guard let best = (weights ?? []).filter({
                  Insights.isNewPR(kg: $0.kg ?? 0, exercise: $0.name, on: record.start, history: log.records, program: program)
              }).max(by: { ($0.kg ?? 0) < ($1.kg ?? 0) }),
              let kg = best.kg else { return nil }
        return "New PR: \(DumbbellWeight.text(kg)) \(best.name), above this phase's \(DumbbellWeight.text(top))"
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

/// An exercise with its peak and average heart rate, and a bar for the peak.
struct HardestMoveRow: View {
    let name: String
    let average: Double?
    let peak: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline) {
                Text(name).lineLimit(1)
                Spacer()
                Text(peak.map { "\(Int($0))" } ?? "--").monospacedDigit().foregroundStyle(Theme.heart)
                Text("peak · avg \(average.map { "\(Int($0))" } ?? "--")").font(.caption).foregroundStyle(Theme.muted)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.track)
                    Capsule().fill(Theme.heart).frame(width: geo.size.width * min((peak ?? 0) / 190, 1))
                }
            }
            .frame(height: 6)
        }
        .padding(.vertical, 2)
    }
}
