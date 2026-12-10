import HealthKit
import SwiftUI
import WatchConnectivity
import WatchKit

/// The phone launches the watch app with a workout configuration when the player opens.
final class AppDelegate: NSObject, WKApplicationDelegate {
    func handle(_ workoutConfiguration: HKWorkoutConfiguration) {
        Task { @MainActor in await WorkoutManager.shared.start() }
    }

    /// Also on a background launch: the phone's drinks then reach the water complication.
    func applicationDidFinishLaunching() {
        Task { @MainActor in
            WatchSession.shared.activate()
            WaterTracker.shared.onChange = { WatchSession.shared.send($0) }
        }
    }

    /// The phone sent something (a drink) while the app wasn't running: take it in, let Health be
    /// read and the complication redraw, then tell watchOS it's done.
    func handle(_ backgroundTasks: Set<WKRefreshBackgroundTask>) {
        for task in backgroundTasks {
            guard let connectivity = task as? WKWatchConnectivityRefreshBackgroundTask else {
                task.setTaskCompletedWithSnapshot(false)
                continue
            }
            Task { @MainActor in
                WatchSession.shared.activate()
                for _ in 0..<20 where WCSession.default.activationState != .activated || WCSession.default.hasContentPending {
                    try? await Task.sleep(for: .milliseconds(500))
                }
                await WaterTracker.shared.refresh()
                connectivity.setTaskCompletedWithSnapshot(false)
            }
        }
    }
}

@main
struct MyFitnessWatchApp: App {
    @WKApplicationDelegateAdaptor private var appDelegate: AppDelegate
    @StateObject private var session = WatchSession.shared
    @StateObject private var workout = WorkoutManager.shared
    @StateObject private var timer = WatchTimerRunner()
    @Environment(\.scenePhase) private var scenePhase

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
                    workout.onEndRequested = { [session, timer] activity in
                        if activity == .timer { timer.handle(.end) } else { session.send(WatchCommand.end) }
                    }
                    WaterTracker.shared.onChange = { [session] in session.send($0) }
                }
                .onChange(of: session.snapshot) { _, snapshot in
                    workout.follow(snapshot, timeline: session.timeline)
                }
                // Back on screen: re-read today's water (Health sync may have brought the phone's drinks).
                .onChange(of: scenePhase) { _, phase in
                    guard phase == .active else { return }
                    Task { await WaterTracker.shared.refresh() }
                    session.catchUpWater()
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
        // Closed some other way (the system dismissing it): take it as Keep going.
        .fullScreenCover(isPresented: Binding(get: { workout.isAskingStillWorkingOut },
                                              set: { if !$0, workout.isAskingStillWorkingOut { workout.keepGoing() } })) {
            StillWorkingOutView(title: timeline.title,
                                position: timeline.position(at: snapshot.estimatedTime(at: .now), skipping: Set(snapshot.skipped)),
                                keepGoing: { workout.keepGoing() },
                                end: { workout.endFromWatch() })
        }
    }
}

/// Asked after 10 minutes paused (see `IdleCheck`).
struct StillWorkingOutView: View {
    let title: String
    let position: TimelinePosition
    let keepGoing: () -> Void
    let end: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                Text("PAUSED 10 MIN").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.rest)
                Text("Still working out?").font(.system(size: 20, weight: .bold))
                Text(where_).font(.system(size: 13)).foregroundStyle(Theme.muted)
                Button(action: keepGoing) {
                    Text("Keep going").font(.system(size: 16, weight: .semibold)).frame(maxWidth: .infinity, minHeight: 44)
                        .foregroundStyle(.black).background(Theme.work, in: RoundedRectangle(cornerRadius: 16))
                }
                .buttonStyle(.plain).padding(.top, 4)
                Button(action: end) {
                    Text("End and save").font(.system(size: 16, weight: .semibold)).frame(maxWidth: .infinity, minHeight: 44)
                        .foregroundStyle(Theme.heart).background(Theme.heart.opacity(0.2), in: RoundedRectangle(cornerRadius: 16))
                }
                .buttonStyle(.plain)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .interactiveDismissDisabled()
    }

    private var where_: String {
        guard let n = position.segment?.exerciseNumber, position.exerciseCount > 0 else { return title }
        return "\(title), at exercise \(n) of \(position.exerciseCount)"
    }
}
