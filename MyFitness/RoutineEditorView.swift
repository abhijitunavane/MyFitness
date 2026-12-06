import SwiftUI

/// Pick what to do on each day of the week, and when the program started.
struct RoutineEditorView: View {
    @ObservedObject private var plan = PlanSettings.shared
    @ObservedObject private var store = WorkoutStore.shared

    var body: some View {
        Form {
            Section {
                ForEach(0..<7, id: \.self) { i in
                    Picker(WeeklyRoutine.dayNames[i], selection: $plan.routine.days[i]) {
                        ForEach(options(keeping: plan.routine.days[i]), id: \.self) { option in
                            Label(option.title, systemImage: option.icon).tag(option)
                        }
                    }
                }
            } header: {
                Text("Weekly routine")
            } footer: {
                Text("Rest days don't break your streak. Reminders and the watch face follow this routine.")
            }
            Section {
                DatePicker("Program started", selection: Binding(get: { plan.start }, set: { plan.setStart($0) }),
                           displayedComponents: .date)
            } footer: {
                Text("The week it falls in is week 1. Dumbbell phases go by months from here, and every 4th week is lighter.")
            }
            if plan.routine != .standard {
                Section {
                    Button("Use the standard routine") { plan.routine = .standard }
                }
            }
        }
        .navigationTitle("Routine")
        .navigationBarTitleDisplayMode(.inline)
    }

    /// Every workout in the Library, the walks, and whatever the day has now (even a deleted video).
    private func options(keeping current: PlannedWorkout) -> [PlannedWorkout] {
        var list = store.all.map { PlannedWorkout.video($0.videoID) } + [.briskWalk, .easyWalkOrRest]
        if !list.contains(current) { list.insert(current, at: 0) }
        return list
    }
}
