import SwiftUI

@main
struct MyFitnessApp: App {
    @StateObject private var router = AppRouter.shared

    init() {
        PhoneSession.shared.activate()
        AppRouter.shared.activate()
    }

    var body: some Scene {
        WindowGroup {
            TabView {
                TodayView().tabItem { Label("Today", systemImage: "sun.max") }
                CalendarScreen().tabItem { Label("Calendar", systemImage: "calendar") }
                ProgressScreen().tabItem { Label("Progress", systemImage: "chart.line.uptrend.xyaxis") }
                LibraryView().tabItem { Label("Library", systemImage: "play.rectangle.on.rectangle") }
            }
            .tint(Theme.work)
            .preferredColorScheme(.dark)
            // A video the watch asked for: open it and start it.
            .sheet(item: $router.requested) { timeline in
                NavigationStack { WorkoutDetailView(timeline: timeline, startsAtOnce: true) }
            }
        }
    }
}

extension PlannedWorkout {
    var detail: String {
        switch self {
        case .video(let id):
            guard let t = WorkoutTimeline.bundled(id) else { return "" }
            return "\(Int((t.videoLength / 60).rounded())) min\(t.usesDumbbells ? " · dumbbells" : "")"
        case .briskWalk: return "45–60 min · start it on your watch"
        case .easyWalkOrRest: return "Rest days don't break your week"
        }
    }
}
