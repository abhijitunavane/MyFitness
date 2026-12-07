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
    @StateObject private var timer = WatchTimerRunner()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(session)
                .environmentObject(workout)
                .environmentObject(timer)
                .onAppear {
                    session.activate()
                    workout.onMetrics = { [session] in session.send($0) }
                    workout.onRecord = { [session] in session.send($0) }
                    WaterTracker.shared.onChange = { [session] in session.send($0) }
                }
                .onChange(of: session.snapshot) { _, snapshot in
                    workout.follow(snapshot, timeline: session.timeline)
                }
        }
    }
}

/// The phone's video workout, else one started here, else the last summary, else the start screen.
struct RootView: View {
    @EnvironmentObject private var session: WatchSession
    @EnvironmentObject private var workout: WorkoutManager
    @EnvironmentObject private var timer: WatchTimerRunner

    var body: some View {
        if let snapshot = session.snapshot, let timeline = session.timeline, workout.activity != .timer, !workout.isWalk {
            pages(timeline: timeline, snapshot: snapshot, isReachable: session.isReachable, alwaysSkip: true) {
                session.send($0)
            }
        } else if let snapshot = timer.snapshot, let timeline = timer.timeline {
            pages(timeline: timeline, snapshot: snapshot, isReachable: true, alwaysSkip: false) { timer.handle($0) }
        } else if case .walk(let brisk)? = workout.activity, let startedAt = workout.startedAt {
            WalkView(brisk: brisk, startedAt: startedAt, metrics: workout.metrics) { workout.end() }
        } else if let summary = workout.summary {
            SummaryView(record: summary) { kg in
                if let kg, var updated = workout.summary {
                    updated.dumbbellKg = kg
                    session.send(updated)
                }
                workout.summary = nil
            }
        } else {
            HomeView(openOnPhone: { session.send(OpenVideoRequest(videoID: $0)) },
                     startTimer: { timer.start($0) },
                     startWalk: { brisk in Task { await workout.start(.walk(brisk: brisk)) } })
        }
    }

    private func pages(timeline: WorkoutTimeline, snapshot: WorkoutSnapshot, isReachable: Bool, alwaysSkip: Bool,
                       send: @escaping (WatchCommand) -> Void) -> some View {
        TabView {
            WorkoutView(timeline: timeline, snapshot: snapshot, metrics: workout.metrics) { send(.back) }
            ControlsView(isPlaying: snapshot.isPlaying, isReachable: isReachable, showsAlwaysSkip: alwaysSkip, send: send)
            // A sip in a rest without leaving the workout.
            WaterView(compact: true)
        }
        // Horizontal pages: vertical paging would take the Digital Crown, which means Back here.
        .tabViewStyle(.page)
    }
}
