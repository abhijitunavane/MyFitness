import SwiftUI

/// Today tab: what the weekly routine says to do today, the program phase, and this week so far.
struct TodayView: View {
    @ObservedObject private var log = WorkoutLog.shared
    @State private var showsReminders = false
    @ObservedObject private var planSettings = PlanSettings.shared
    private var program: Program { planSettings.program }

    var body: some View {
        NavigationStack {
            TimelineView(.everyMinute) { context in
                let today = context.date
                let plan = program.plan(on: today)
                List {
                    Section { todayCard(plan, today: today) }
                    Section("Week \(program.week(on: today))") {
                        week(today: today)
                        streak(today: today)
                    }
                    Section("Program") { phase(today: today) }
                    let done = log.records(on: today)
                    if !done.isEmpty {
                        Section("Done today") { ForEach(done) { WorkoutRow(record: $0) } }
                    }
                }
            }
            .navigationTitle("Today")
            .toolbar {
                NavigationLink { RoutineEditorView() } label: { Image(systemName: "calendar.badge.clock") }
                    .accessibilityLabel("Edit routine")
                Button { showsReminders = true } label: { Image(systemName: "bell") }
                    .accessibilityLabel("Reminders")
            }
            .sheet(isPresented: $showsReminders) { ReminderSettingsView() }
        }
    }

    @ViewBuilder private func todayCard(_ plan: PlannedWorkout, today: Date) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(plan.title, systemImage: plan.icon).font(.title3.bold()).foregroundStyle(Theme.work)
            Text(plan.detail).foregroundStyle(.secondary)
            if case .video(let id) = plan, let timeline = WorkoutTimeline.find(id) {
                if timeline.usesDumbbells {
                    Text("Suggested: \(DumbbellWeight.text(program.suggestedKg(on: today)))")
                        .font(.subheadline)
                }
                NavigationLink { WorkoutDetailView(timeline: timeline) } label: {
                    Text("Open workout").font(.headline)
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func week(today: Date) -> some View {
        HStack(spacing: 0) {
            ForEach(program.weekStatus(log.records, today: today)) { day in
                VStack(spacing: 6) {
                    Text(day.date.formatted(.dateTime.weekday(.narrow))).font(.caption).foregroundStyle(.secondary)
                    Circle()
                        .fill(fill(day.state))
                        .overlay(Circle().stroke(day.state == .today ? Theme.work : .clear, lineWidth: 2))
                        .overlay {
                            if day.state == .done {
                                Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(Theme.background)
                            }
                        }
                        .frame(width: 30, height: 30)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(day.date.formatted(.dateTime.weekday(.wide))): \(day.plan.title), \(String(describing: day.state))")
            }
        }
        .padding(.vertical, 4)
    }

    private func streak(today: Date) -> some View {
        let current = program.streak(log.records, today: today)
        let best = program.bestStreak(log.records, today: today)
        return HStack {
            Label(current == 0 ? "No streak yet" : current == 1 ? "1-day streak" : "\(current)-day streak",
                  systemImage: "flame.fill")
                .foregroundStyle(current > 0 ? Theme.work : .secondary)
            Spacer()
            Text("Best \(best)").foregroundStyle(.secondary)
        }
        .font(.subheadline)
        .accessibilityElement(children: .combine)
    }

    private func fill(_ state: Program.DayStatus.State) -> Color {
        switch state {
        case .done: return Theme.work
        case .missed: return Theme.heart.opacity(0.35)
        case .rest: return Theme.rest.opacity(0.35)
        case .today, .upcoming: return Theme.track
        }
    }

    private func phase(today: Date) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("\(program.phase(on: today).title): dumbbells \(program.phase(on: today).weightRange)")
            if program.isLighterWeek(on: today) {
                Text("Lighter week: go a little easier.").foregroundStyle(Theme.rest)
            } else {
                Text("Every 4th week is a lighter week.").foregroundStyle(.secondary)
            }
        }
        .font(.subheadline)
    }
}

/// A logged workout in a list.
struct WorkoutRow: View {
    let record: WorkoutRecord
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(record.title).font(.headline)
            Text(summary).font(.subheadline).foregroundStyle(.secondary)
        }
    }

    private var summary: String {
        var parts = [record.start.formatted(date: .omitted, time: .shortened), record.duration.clockString]
        if let done = record.exercisesDone, let total = record.exerciseCount { parts.append("\(done)/\(total) exercises") }
        if let kcal = record.activeEnergy { parts.append("\(Int(kcal.rounded())) kcal") }
        if let hr = record.averageHeartRate { parts.append("\(Int(hr.rounded())) bpm") }
        if let kg = record.dumbbellKg { parts.append(DumbbellWeight.text(kg)) }
        return parts.joined(separator: " · ")
    }
}
