import SwiftUI

@main
struct MyFitnessApp: App {
    init() { PhoneSession.shared.activate() }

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
        }
    }
}

extension PlannedWorkout {
    var title: String {
        switch self {
        case .video(let id): return WorkoutTimeline.bundled(id)?.title ?? "Video workout"
        case .briskWalk: return "Brisk walk"
        case .easyWalkOrRest: return "Easy walk + stretch, or rest"
        }
    }

    var detail: String {
        switch self {
        case .video(let id):
            guard let t = WorkoutTimeline.bundled(id) else { return "" }
            return "\(Int((t.videoLength / 60).rounded())) min\(t.usesDumbbells ? " · dumbbells" : "")"
        case .briskWalk: return "45–60 min · start it on your watch"
        case .easyWalkOrRest: return "Rest days don't break your week"
        }
    }

    var icon: String {
        switch self {
        case .video: return "flame.fill"
        case .briskWalk: return "figure.walk"
        case .easyWalkOrRest: return "leaf.fill"
        }
    }
}
