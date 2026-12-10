import SwiftUI

@main
struct MyFitnessApp: App {
    @StateObject private var router = AppRouter.shared
    @Environment(\.scenePhase) private var scenePhase

    init() {
        PhoneSession.shared.activate()
        AppRouter.shared.activate()
        ReminderScheduler.shared.activate()
        WaterReminders.shared.activate()
        FolderCopy.shared.activate()
        WorkoutActivityController.endLeftovers()
    }

    var body: some Scene {
        WindowGroup {
            TabView {
                TodayView().tabItem { Label("Today", systemImage: "sun.max") }
                CalendarScreen().tabItem { Label("Calendar", systemImage: "calendar") }
                ProgressScreen().tabItem { Label("Progress", systemImage: "chart.line.uptrend.xyaxis") }
                LibraryView().tabItem { Label("Library", systemImage: "play.rectangle.on.rectangle") }
                SettingsView().tabItem { Label("Settings", systemImage: "gearshape") }
            }
            .tint(Theme.work)
            .preferredColorScheme(.dark)
            // A video the watch asked for: open it and start it.
            .sheet(item: Binding(get: { router.sheet.current },
                                 set: { if $0 == nil { router.sheetClosedByUser() } }),
                   onDismiss: { router.sheetDismissed() }) { request in
                NavigationStack { WorkoutDetailView(timeline: request.item, startsAtOnce: true) }
            }
            // The Live Activity's Resume button.
            .onOpenURL { router.openURL($0) }
            // "In order": a logged workout moves the next step on (synced to the watch).
            .onReceive(WorkoutLog.shared.$records) { PlanSettings.shared.refreshRotation(records: $0) }
            // Keep two weeks of reminders ahead, whenever the app comes back.
            // A video asked for from a notification opens once the app is fully in front.
            .onChange(of: scenePhase, initial: true) { _, phase in
                guard phase == .active else { return }
                PlanSettings.shared.refreshRotation(records: WorkoutLog.shared.records)
                ReminderScheduler.shared.reschedule()
                WaterReminders.shared.refreshAndReschedule()
                router.openPending(sceneIsActive: true)
            }
        }
    }
}

extension PlannedWorkout {
    var detail: String {
        switch self {
        case .video(let id):
            guard let t = WorkoutTimeline.find(id) else { return "" }
            return "\(Int((t.videoLength / 60).rounded())) min\(t.usesDumbbells ? " · dumbbells" : "")"
        case .briskWalk: return "45–60 min · start it on your watch"
        case .easyWalkOrRest: return "Rest days don't break your week"
        }
    }
}
