import AppIntents

/// "What's my workout today?": answers without opening the app.
struct TodaysWorkoutIntent: AppIntent {
    static let title: LocalizedStringResource = "Today's Workout"
    static let description = IntentDescription("Says what the weekly routine has for today.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let text = Program.standard.todaySummary(on: Date(), records: WorkoutLog.shared.records)
        return .result(dialog: IntentDialog(stringLiteral: text))
    }
}

/// "Start today's workout": opens today's video and starts it. Walks start on the watch.
struct StartTodaysWorkoutIntent: AppIntent {
    static let title: LocalizedStringResource = "Start Today's Workout"
    static let description = IntentDescription("Opens today's video workout and starts it.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let plan = Program.standard.plan(on: Date())
        guard case .video(let id) = plan, let timeline = WorkoutTimeline.bundled(id) else {
            let text = Program.standard.todaySummary(on: Date(), records: WorkoutLog.shared.records)
            return .result(dialog: IntentDialog(stringLiteral: text))
        }
        AppRouter.shared.requested = timeline
        return .result(dialog: IntentDialog(stringLiteral: "Starting \(timeline.title)."))
    }
}

struct MyFitnessShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: StartTodaysWorkoutIntent(),
                    phrases: ["Start today's workout in \(.applicationName)",
                              "Start my \(.applicationName) workout"],
                    shortTitle: "Start Workout", systemImageName: "flame.fill")
        AppShortcut(intent: TodaysWorkoutIntent(),
                    phrases: ["What's my workout today in \(.applicationName)",
                              "What's today's \(.applicationName) workout"],
                    shortTitle: "Today's Workout", systemImageName: "calendar")
    }
}
