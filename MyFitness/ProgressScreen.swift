import Charts
import SwiftUI

/// Progress tab: totals, personal records, heart rate on the same video over time, body
/// measurements, minutes per program week and the dumbbell weight over time.
struct ProgressScreen: View {
    @ObservedObject private var log = WorkoutLog.shared
    @ObservedObject private var planSettings = PlanSettings.shared
    private var program: Program { planSettings.program }
    @ObservedObject private var bodyLog = BodyLog.shared
    @State private var hrVideo: String?

    var body: some View {
        NavigationStack {
            List {
                Section { totals }
                Section("Personal records") { recordsList }
                Section {
                    heartRate
                } header: {
                    Text("Heart rate on the same video")
                } footer: {
                    Text("Your average heart rate each time you did the video. As you get fitter, the same workout takes less effort.")
                }
                Section("Body") {
                    NavigationLink { BodyLogView() } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(bodyLog.all.isEmpty ? "Log your weight and waist" : "Weight")
                                .font(.subheadline).foregroundStyle(.secondary)
                            BodySummary(kind: .weight, entries: bodyLog.entries(.weight))
                            if !bodyLog.entries(.waist).isEmpty {
                                Text("Waist").font(.subheadline).foregroundStyle(.secondary)
                                BodySummary(kind: .waist, entries: bodyLog.entries(.waist))
                            }
                        }
                    }
                }
                Section("Minutes per week") { minutesChart }
                Section("Dumbbell weight") { weightChart }
            }
            .navigationTitle("Progress")
        }
    }

    private var totals: some View {
        let records = log.records
        return HStack {
            tile("\(records.count)", "workouts")
            tile("\(Int((records.reduce(0) { $0 + $1.duration } / 60).rounded()))", "minutes")
            tile("\(Int(records.compactMap(\.activeEnergy).reduce(0, +).rounded()))", "active kcal")
        }
    }

    private func tile(_ value: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.title2.bold().monospacedDigit()).foregroundStyle(Theme.work)
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private var recordsList: some View {
        let best = Insights.personalRecords(log.records)
        if best.isEmpty {
            Text("Your bests show up here after a few workouts.").foregroundStyle(.secondary)
        } else {
            if let r = best.mostCalories, let k = r.activeEnergy {
                recordRow("Most active calories", "\(Int(k.rounded())) kcal", r)
            }
            if let r = best.longest { recordRow("Longest workout", "\(Int((r.duration / 60).rounded())) min", r) }
            if let r = best.mostExercises, let n = r.exercisesDone { recordRow("Most exercises done", "\(n)", r) }
            ForEach(best.heaviest, id: \.videoID) { h in
                LabeledContent {
                    Text(DumbbellWeight.text(h.kg)).monospacedDigit()
                } label: {
                    Text("Heaviest: \(WorkoutTimeline.find(h.videoID)?.title ?? "Video")")
                    Text(h.date.formatted(date: .abbreviated, time: .omitted))
                }
            }
            if case let streak = program.bestStreak(log.records, today: Date()), streak > 1 {
                LabeledContent("Longest streak", value: "\(streak) days")
            }
        }
    }

    private func recordRow(_ title: String, _ value: String, _ r: WorkoutRecord) -> some View {
        LabeledContent {
            Text(value).monospacedDigit()
        } label: {
            Text(title)
            Text("\(r.title) · \(r.start.formatted(date: .abbreviated, time: .omitted))")
        }
    }

    @ViewBuilder private var heartRate: some View {
        let videos = Insights.videosWithHeartRateTrend(log.records)
        if videos.isEmpty {
            Text("Do a video twice with your watch on to see this.").foregroundStyle(.secondary)
        } else {
            let id = hrVideo.flatMap { videos.contains($0) ? $0 : nil } ?? videos[0]
            if videos.count > 1 {
                Picker("Video", selection: Binding(get: { id }, set: { hrVideo = $0 })) {
                    ForEach(videos, id: \.self) { Text(WorkoutTimeline.find($0)?.title ?? "Video").tag($0) }
                }
            }
            let points = Insights.heartRateTrend(log.records, videoID: id)
            Chart(points) { p in
                LineMark(x: .value("Date", p.date), y: .value("bpm", p.bpm))
                PointMark(x: .value("Date", p.date), y: .value("bpm", p.bpm))
            }
            .foregroundStyle(.red)
            .chartYScale(domain: ((points.map(\.bpm).min() ?? 60) - 5)...((points.map(\.bpm).max() ?? 180) + 5))
            .chartYAxisLabel("bpm")
            .frame(height: 160)
            if let change = Insights.heartRateChange(points).map({ Int($0.rounded()) }) {
                Text(change < 0 ? "\(-change) bpm lower than your first times. Getting fitter."
                     : change > 0 ? "\(change) bpm higher than your first times."
                     : "About the same as your first times.")
                    .font(.subheadline).foregroundStyle(change < 0 ? Theme.work : .secondary)
            }
        }
    }

    @ViewBuilder private var minutesChart: some View {
        let weeks = program.weeklyTotals(log.records)
        if weeks.isEmpty {
            Text("Finish a workout to see your weeks.").foregroundStyle(.secondary)
        } else {
            Chart(weeks) { w in
                BarMark(x: .value("Week", "W\(w.week)"), y: .value("Minutes", w.minutes))
                    .foregroundStyle(Theme.work)
            }
            .frame(height: 180)
        }
    }

    @ViewBuilder private var weightChart: some View {
        let points = Program.weightTrend(log.records)
        if points.isEmpty {
            Text("Log the weight after a dumbbell workout to see it here.").foregroundStyle(.secondary)
        } else {
            Chart(points) { p in
                LineMark(x: .value("Date", p.date), y: .value("kg", p.kg))
                PointMark(x: .value("Date", p.date), y: .value("kg", p.kg))
            }
            .foregroundStyle(Theme.rest)
            .chartYAxisLabel("kg")
            .frame(height: 180)
        }
    }
}
