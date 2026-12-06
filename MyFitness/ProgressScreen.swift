import Charts
import SwiftUI

/// Progress tab: workouts and minutes per program week, and the dumbbell weight over time.
struct ProgressScreen: View {
    @ObservedObject private var log = WorkoutLog.shared
    @ObservedObject private var planSettings = PlanSettings.shared
    private var program: Program { planSettings.program }

    var body: some View {
        NavigationStack {
            List {
                Section { totals }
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
