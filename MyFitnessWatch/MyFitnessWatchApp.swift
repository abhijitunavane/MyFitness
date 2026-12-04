import SwiftUI

@main
struct MyFitnessWatchApp: App {
    @StateObject private var session = WatchSession()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(session)
                .onAppear { session.activate() }
        }
    }
}

/// Waiting until the phone opens a video workout, then the workout and its controls.
struct RootView: View {
    @EnvironmentObject private var session: WatchSession

    var body: some View {
        if let snapshot = session.snapshot, let timeline = session.timeline {
            TabView {
                WorkoutView(timeline: timeline, snapshot: snapshot) { session.send(.back) }
                ControlsView(isPlaying: snapshot.isPlaying, isReachable: session.isReachable) { session.send($0) }
            }
            // Horizontal pages: vertical paging would take the Digital Crown, which means Back here.
            .tabViewStyle(.page)
        } else {
            WaitingView()
        }
    }
}

private struct WaitingView: View {
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "iphone").font(.system(size: 30)).foregroundStyle(Theme.work)
            Text("Start a video workout on your iPhone")
                .font(.system(size: 15, weight: .semibold))
                .multilineTextAlignment(.center)
        }
    }
}
