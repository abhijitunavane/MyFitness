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
    @State private var heatDay: Insights.HeatDay?

    var body: some View {
        NavigationStack {
            List {
                Section { totals }
                Section { MuscleWeekCard() }
                let year = Insights.yearGrid(log.records, today: .now)
                Section {
                    YearHeatmap(weeks: year) { heatDay = $0 }
                } header: {
                    HStack {
                        Text("Your year")
                        Spacer()
                        Text("\(Insights.workoutsInYearGrid(year)) logged")
                    }
                } footer: {
                    Text("Lime: a workout. Dark green: a walk. Tap a day to see it. Longest run: \(program.bestStreak(log.records, today: .now)) days.")
                }
                Section("Personal records") { recordsList }
                let moves = Insights.hardestMoves(log.records, now: .now)
                if !moves.isEmpty {
                    Section {
                        ForEach(moves) { HardestMoveRow(name: $0.name, average: $0.averageHeartRate, peak: $0.peakHeartRate) }
                    } header: {
                        Text("Hardest moves · last 4 weeks")
                    } footer: {
                        Text("Ranked by peak heart rate, averaged over every time you did it.")
                    }
                }
                let heaviest = Insights.heaviestPerExercise(log.records).prefix(5)
                if !heaviest.isEmpty {
                    Section {
                        ForEach(Array(heaviest)) { best in
                            HStack {
                                Text(best.name)
                                Spacer()
                                Text(DumbbellWeight.text(best.kg)).bold().monospacedDigit()
                                if program.isAbovePhase(best.kg, on: best.date) {
                                    Text("PR").font(.caption2.bold()).foregroundStyle(.black).padding(.horizontal, 5)
                                        .padding(.vertical, 2).background(Theme.work, in: RoundedRectangle(cornerRadius: 5))
                                }
                            }
                        }
                    } header: {
                        Text("Heaviest per exercise")
                    } footer: {
                        Text("PR: above what that phase of the plan suggests (\(program.phase(on: .now).title): \(program.phase(on: .now).weightRange)).")
                    }
                }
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
            .sheet(item: $heatDay) { day in
                NavigationStack {
                    List(log.records(on: day.date)) { r in
                        VStack(alignment: .leading) {
                            Text(r.title)
                            Text("\(r.start.formatted(date: .omitted, time: .shortened)) · \(r.duration.clockString)")
                                .font(.caption).foregroundStyle(Theme.muted)
                        }
                    }
                    .overlay { if log.records(on: day.date).isEmpty { Text("Nothing logged.").foregroundStyle(Theme.muted) } }
                    .navigationTitle(day.date.formatted(date: .abbreviated, time: .omitted))
                    .navigationBarTitleDisplayMode(.inline)
                }
                .presentationDetents([.medium])
                .preferredColorScheme(.dark)
            }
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

/// 53 weeks of small squares, a column per week, Monday at the top; a month name under the first
/// week of each month.
struct YearHeatmap: View {
    let weeks: [[Insights.HeatDay]]
    let tap: (Insights.HeatDay) -> Void

    var body: some View {
        GeometryReader { geo in
            let gap: CGFloat = 1.5
            let size = (geo.size.width - gap * CGFloat(weeks.count - 1)) / CGFloat(weeks.count)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: gap) {
                    ForEach(weeks.indices, id: \.self) { w in
                        VStack(spacing: gap) {
                            ForEach(weeks[w]) { day in
                                RoundedRectangle(cornerRadius: 1.2).fill(color(day.level))
                                    .frame(width: size, height: size)
                                    .contentShape(Rectangle())
                                    .onTapGesture { if day.level != .future { tap(day) } }
                            }
                        }
                    }
                }
                ZStack(alignment: .topLeading) {
                    ForEach(weeks.indices, id: \.self) { w in
                        if let label = monthLabel(w) {
                            Text(label).font(.system(size: 9)).foregroundStyle(Theme.muted)
                                .offset(x: CGFloat(w) * (size + gap))
                        }
                    }
                }
            }
        }
        .frame(height: 7 * 6.5 + 18)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(Insights.workoutsInYearGrid(weeks)) workouts in the last 12 months")
    }

    private func monthLabel(_ w: Int) -> String? {
        let cal = Calendar.current
        let first = weeks[w][0].date
        guard w == 0 || cal.component(.month, from: first) != cal.component(.month, from: weeks[w - 1][0].date),
              w < weeks.count - 2 else { return nil }
        return first.formatted(.dateTime.month(.abbreviated))
    }

    private func color(_ level: Insights.HeatDay.Level) -> Color {
        switch level {
        case .workout: return Theme.work
        case .walk: return Theme.work.opacity(0.45)
        case .none: return Theme.track
        case .future: return .clear
        }
    }
}
