import SwiftUI

/// The watch's start screen: today's plan, video workouts (played on the iPhone, or as a timer
/// here), and walks.
struct HomeView: View {
    let openOnPhone: (String) -> Void
    let startTimer: (WorkoutTimeline) -> Void
    let startWalk: (Bool) -> Void
    @State private var asked: String?
    @ObservedObject private var store = WorkoutStore.shared
    @ObservedObject private var planSettings = PlanSettings.shared

    var body: some View {
        let plan = planSettings.program.plan(on: .now)
        List {
            Section {
                Label(plan.title, systemImage: plan.icon).foregroundStyle(Theme.work)
                    .font(.system(size: 15, weight: .semibold))
            } header: {
                Text("Today")
            }
            ForEach(store.all) { t in
                Section(t.title) {
                    Button {
                        openOnPhone(t.videoID)
                        asked = t.videoID
                    } label: {
                        Label(asked == t.videoID ? "Check your iPhone" : "Play on iPhone", systemImage: "iphone")
                    }
                    Button { startTimer(t) } label: { Label("Timer on watch", systemImage: "timer") }
                }
            }
            Section("Walks") {
                Button { startWalk(true) } label: { Label("Brisk walk", systemImage: "figure.walk") }
                Button { startWalk(false) } label: { Label("Easy walk", systemImage: "leaf") }
            }
        }
    }
}

/// A walk in progress: time, heart rate, calories, and End.
struct WalkView: View {
    let brisk: Bool
    let startedAt: Date
    let metrics: LiveMetrics?
    let end: () -> Void

    var body: some View {
        VStack(spacing: 6) {
            Text(brisk ? "Brisk walk" : "Easy walk")
                .font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.work)
            TimelineView(.periodic(from: .now, by: 1)) { context in
                Text(max(0, context.date.timeIntervalSince(startedAt)).clockString)
                    .font(.system(size: 40, weight: .bold, design: .rounded)).monospacedDigit()
            }
            HStack {
                Label(metrics?.heartRateText ?? "--", systemImage: "heart.fill").foregroundStyle(Theme.heart)
                Spacer()
                Text("\(metrics?.activeEnergyText ?? "0") kcal").foregroundStyle(Theme.energy)
            }
            .font(.system(size: 15, weight: .semibold)).monospacedDigit()
            Button("End", role: .destructive, action: end).tint(Theme.heart)
        }
    }
}
