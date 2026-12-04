import HealthKit
import SwiftUI
import WatchKit

/// The phone launches the watch app with a workout configuration when the player opens.
final class AppDelegate: NSObject, WKApplicationDelegate {
    func handle(_ workoutConfiguration: HKWorkoutConfiguration) {
        Task { @MainActor in await WorkoutManager.shared.start() }
    }
}

@main
struct MyFitnessWatchApp: App {
    @WKApplicationDelegateAdaptor private var appDelegate: AppDelegate
    @StateObject private var session = WatchSession()
    @StateObject private var workout = WorkoutManager.shared

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(session)
                .environmentObject(workout)
                .onAppear {
                    session.activate()
                    workout.onMetrics = { [session] in session.send($0) }
                    workout.onRecord = { [session] in session.send($0) }
                }
                .onChange(of: session.snapshot) { _, snapshot in
                    workout.follow(snapshot, timeline: session.timeline)
                }
        }
    }
}

/// Waiting until the phone opens a video workout, then the workout and its controls.
struct RootView: View {
    @EnvironmentObject private var session: WatchSession
    @EnvironmentObject private var workout: WorkoutManager

    var body: some View {
        if let snapshot = session.snapshot, let timeline = session.timeline {
            TabView {
                WorkoutView(timeline: timeline, snapshot: snapshot, metrics: workout.metrics) { session.send(.back) }
                ControlsView(isPlaying: snapshot.isPlaying, isReachable: session.isReachable) { session.send($0) }
            }
            // Horizontal pages: vertical paging would take the Digital Crown, which means Back here.
            .tabViewStyle(.page)
        } else if let summary = workout.summary {
            SummaryView(record: summary) { kg in
                if let kg, var updated = workout.summary {
                    updated.dumbbellKg = kg
                    session.send(updated)
                }
                workout.summary = nil
            }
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
