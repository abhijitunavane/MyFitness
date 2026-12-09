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
                    workout.onFinished = { [session] in session.send(WatchCommand.end) }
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
    /// Home's page, kept while a workout runs, so ending one comes back to the same page.
    @SceneStorage("homePage") private var homePage = 0
    /// The workout's page (Workout, Controls, Water), kept when the screen changes under it.
    @State private var workoutPage = 0
    @State private var asked: PhoneAsk?

    var body: some View {
        content
            // A new workout opens on its Workout page.
            .onChange(of: session.snapshot?.workoutID) { old, new in
                if new != nil, new != old { workoutPage = 0; asked = nil }
            }
            .onChange(of: timer.snapshot?.workoutID) { old, new in
                if new != nil, new != old { workoutPage = 0 }
            }
            // The water complication: home's Water page, or the Water page of a running workout.
            .onOpenURL { url in
                guard WatchLink.opensWater(url) else { return }
                homePage = 1
                workoutPage = 2
            }
    }

    @ViewBuilder private var content: some View {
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
            HomeView(page: $homePage, asked: $asked,
                     openOnPhone: { session.send(OpenVideoRequest(videoID: $0)) },
                     startTimer: { timer.start($0) },
                     startWalk: { brisk in Task { await workout.start(.walk(brisk: brisk)) } })
        }
    }

    private func pages(timeline: WorkoutTimeline, snapshot: WorkoutSnapshot, isReachable: Bool, alwaysSkip: Bool,
                       send: @escaping (WatchCommand) -> Void) -> some View {
        TabView(selection: $workoutPage) {
            WorkoutView(timeline: timeline, snapshot: snapshot, metrics: workout.metrics) { send(.back) }.tag(0)
            ControlsView(isPlaying: snapshot.isPlaying, isReachable: isReachable, showsAlwaysSkip: alwaysSkip, send: send)
                .tag(1)
            // A sip in a rest without leaving the workout.
            WaterView(compact: true).tag(2)
        }
        // Horizontal pages: vertical paging would take the Digital Crown, which means Back here.
        .tabViewStyle(.page)
    }
}
