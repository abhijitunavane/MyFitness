import SwiftUI

/// The watch's start screen, one idea per page, paged up and down with the Digital Crown:
/// Today (one tap to start), Water, Other workouts, Walks.
struct HomeView: View {
    @Binding var page: Int
    @Binding var asked: PhoneAsk?
    let openOnPhone: (String) -> Void
    let startTimer: (WorkoutTimeline) -> Void
    let startWalk: (Bool) -> Void
    @ObservedObject private var store = WorkoutStore.shared
    @ObservedObject private var planSettings = PlanSettings.shared

    var body: some View {
        // Re-read at each minute so Today moves on after midnight.
        TimelineView(.everyMinute) { context in
            let today = WatchToday(program: planSettings.program, workouts: store.all, on: context.date)
            // With a selection, a page stays put when its content changes (logging water) and
            // comes back after a workout.
            TabView(selection: $page) {
                todayPage(today).tag(0)
                WaterView().tag(1)
                otherWorkouts(today.others(store.all)).tag(2)
                walks.tag(3)
            }
            .tabViewStyle(.verticalPage)
        }
    }

    private func todayPage(_ today: WatchToday) -> some View {
        // On a small watch (40 mm) a tighter version, so both buttons stay on screen.
        ViewThatFits(in: .vertical) {
            todayContent(today, roomy: true)
            todayContent(today, roomy: false)
        }
    }

    private func todayContent(_ today: WatchToday, roomy: Bool) -> some View {
        VStack(alignment: .leading, spacing: roomy ? 6 : 4) {
            Text(today.heading).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.work)
            Text(today.title).font(.system(size: roomy ? 18 : 16, weight: .bold)).lineLimit(roomy ? 2 : 1)
                .minimumScaleFactor(0.8)
            if let detail = today.detail, today.lighterWeek == nil || roomy {
                Text(detail).font(.system(size: 13)).foregroundStyle(Theme.muted).monospacedDigit()
            }
            if let lighter = today.lighterWeek {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Lighter week").font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.rest)
                    Text(lighter.title).font(.system(size: 13)).monospacedDigit()
                    if roomy { Text(lighter.backTo).font(.system(size: 11)).foregroundStyle(Theme.muted) }
                }
                .padding(.horizontal, 10).padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.rest.opacity(0.18), in: RoundedRectangle(cornerRadius: 12))
            }
            Spacer(minLength: 0)
            switch today.start {
            case .video(let id):
                bigButton(isAsking(id) ? "Check iPhone" : "Start", note: roomy ? "video plays on iPhone" : nil,
                          symbol: "play.fill") { ask(id) }
                if let t = store.all.first(where: { $0.videoID == id }) {
                    // Small, so the page fits a 40 mm screen.
                    Button { startTimer(t) } label: {
                        Label("Timer only", systemImage: "timer").font(.system(size: 14, weight: .semibold))
                            .frame(maxWidth: .infinity, minHeight: 34)
                            .background(Theme.track, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            case .walk(let brisk):
                bigButton(brisk ? "Start walk" : "Start easy walk", note: nil, symbol: "figure.walk") {
                    startWalk(brisk)
                }
            case .rest:
                Text("Rest and recover. A walk keeps you moving.").font(.system(size: 13)).foregroundStyle(Theme.muted)
                bigButton("Easy walk", note: nil, symbol: "leaf") { startWalk(false) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func bigButton(_ title: String, note: String?, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 1) {
                Label(title, systemImage: symbol).font(.system(size: 17, weight: .bold))
                if let note { Text(note).font(.system(size: 11, weight: .medium)).opacity(0.75) }
            }
            .frame(maxWidth: .infinity, minHeight: 56)
            .foregroundStyle(.black)
            .background(Theme.work, in: RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
    }

    private func isAsking(_ videoID: String) -> Bool { asked?.isWaiting(for: videoID, at: .now) == true }

    private func ask(_ videoID: String) {
        guard !isAsking(videoID) else { return }      // asked already: don't send it again
        openOnPhone(videoID)
        let ask = PhoneAsk(videoID: videoID, at: .now)
        asked = ask
        // Back to Start after a while, in case the phone never opened it.
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(PhoneAsk.shownFor))
            if asked == ask { asked = nil }
        }
    }

    private func otherWorkouts(_ workouts: [WorkoutTimeline]) -> some View {
        // Cards in a ScrollView, not List rows: a row with two buttons can fire both.
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Text("OTHER WORKOUTS").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.work)
                ForEach(workouts) { t in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(t.title).font(.system(size: 15, weight: .semibold)).lineLimit(2)
                        HStack(spacing: 6) {
                            pill(isAsking(t.videoID) ? "Check" : "iPhone", symbol: "iphone") { ask(t.videoID) }
                            pill("Timer", symbol: "timer") { startTimer(t) }
                        }
                    }
                    .padding(8)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14))
                }
                if workouts.isEmpty {
                    Text("Add workouts in the iPhone's Library.").font(.system(size: 13)).foregroundStyle(Theme.muted)
                }
            }
        }
    }

    private func pill(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            smallLabel(title, symbol: symbol)
                .frame(maxWidth: .infinity, minHeight: 36)
                .background(Theme.track, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func smallLabel(_ title: String, symbol: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: symbol)
            Text(title).lineLimit(1).minimumScaleFactor(0.7)
        }
        .font(.system(size: 13, weight: .semibold))
    }

    private var walks: some View {
        List {
            Section("Walks") {
                Button { startWalk(true) } label: {
                    Label { walkLabel("Brisk walk", "45–60 min") } icon: { Image(systemName: "figure.walk") }
                }
                Button { startWalk(false) } label: {
                    Label { walkLabel("Easy walk", "with stretching") } icon: { Image(systemName: "leaf") }
                }
            }
        }
    }

    private func walkLabel(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title)
            Text(detail).font(.system(size: 12)).foregroundStyle(Theme.muted)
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
