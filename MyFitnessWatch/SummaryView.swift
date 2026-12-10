import SwiftUI

/// After a workout: time, calories, heart rate, and (for a dumbbell video) the weight used,
/// picked with the Digital Crown and remembered per video for next time.
struct SummaryView: View {
    let record: WorkoutRecord
    /// Called with the weight picked (nil for a video without dumbbells).
    let done: (Double?) -> Void
    @State private var kg: Double
    private let usesDumbbells: Bool
    private let startKg: Double

    init(record: WorkoutRecord, done: @escaping (Double?) -> Void) {
        self.record = record
        self.done = done
        // The weight logged for this workout, else the plan's for the exercises (in your pairs).
        let timeline = record.videoID.flatMap { WorkoutTimeline.find($0) }
        let planned = timeline.flatMap { ExerciseWeights.mostUsed(ExerciseWeights.initial($0, planKg: Program.current.suggestedKg(on: record.start),
                                                                                         dumbbells: DumbbellSettings.shared.set)) }
        startKg = record.dumbbellKg ?? planned ?? Program.current.suggestedKg(on: record.start)
        _kg = State(initialValue: startKg)
        usesDumbbells = record.videoID.flatMap { WorkoutTimeline.find($0) }?.usesDumbbells ?? false
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Text("Workout done").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.work)
                Text(record.title).font(.system(size: 15, weight: .bold)).lineLimit(2)
                HStack {
                    stat(record.duration.clockString, "time", .white)
                    stat(record.activeEnergy.map { "\(Int($0.rounded()))" } ?? "--", "kcal", Theme.energy)
                    stat(record.averageHeartRate.map { "\(Int($0.rounded()))" } ?? "--", "avg bpm", Theme.heart)
                }
                if let n = record.exercisesDone, let total = record.exerciseCount {
                    Text("\(n) of \(total) exercises").font(.system(size: 13)).foregroundStyle(Theme.muted)
                }
                if let hardest = record.hardestMoves(limit: 1).first {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Hardest move").font(.system(size: 12)).foregroundStyle(Theme.muted)
                        Text(hardest.name).font(.system(size: 15, weight: .bold)).lineLimit(2)
                        Text("\(Int(hardest.peakHeartRate ?? 0)) peak · \(Int(hardest.averageHeartRate ?? 0)) avg")
                            .font(.system(size: 13)).foregroundStyle(Theme.heart).monospacedDigit()
                    }
                    .padding(8).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12))
                }
                if usesDumbbells {
                    Text("Dumbbells").font(.system(size: 13)).foregroundStyle(Theme.muted)
                    Text(DumbbellWeight.text(picked))
                        .font(.system(size: 28, weight: .bold, design: .rounded)).monospacedDigit()
                        .frame(maxWidth: .infinity)
                        .focusable()
                        .digitalCrownRotation($kg, from: 0, through: DumbbellWeight.maximum,
                                              by: DumbbellWeight.step, sensitivity: .low)
                }
                Button("Done") {
                    let picked = usesDumbbells ? self.picked : nil
                    // A phone video has the phone's own summary: only a weight turned to here goes, so it
                    // doesn't undo that one. A timer workout's weight is only picked here: always sent.
                    let unchanged = picked == DumbbellSettings.shared.set.nearest(startKg)
                    done(record.kind == .video && unchanged ? nil : picked)
                }
                .tint(Theme.work)
            }
        }
    }

    /// The crown's weight, as one of your pairs.
    private var picked: Double { DumbbellSettings.shared.set.nearest(kg) }

    private func stat(_ value: String, _ label: String, _ color: Color) -> some View {
        VStack(spacing: 0) {
            Text(value).font(.system(size: 17, weight: .bold, design: .rounded)).monospacedDigit().foregroundStyle(color)
            Text(label).font(.system(size: 11)).foregroundStyle(Theme.muted)
        }
        .frame(maxWidth: .infinity)
    }

}
