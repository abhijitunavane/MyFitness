import SwiftUI

/// Pick what to do on each day of the week, and when the program started.
struct RoutineEditorView: View {
    @ObservedObject private var plan = PlanSettings.shared
    @ObservedObject private var store = WorkoutStore.shared

    var body: some View {
        Form {
            Section {
                Picker("Routine", selection: Binding(get: { plan.routine.mode == .inOrder },
                                                     set: { plan.useOrder($0, next: 0) })) {
                    Text("By weekday").tag(false)
                    Text("In order").tag(true)
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
            } footer: {
                Text(plan.routine.mode == .inOrder
                     ? "The next workout is the one after the last you did, whatever the day. Miss Tuesday and it's still waiting on Wednesday."
                     : "Each weekday has its own workout.")
            }
            if plan.routine.mode == .inOrder { orderSection } else { weekdaySection }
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
        .toolbar { if plan.routine.mode == .inOrder { EditButton() } }
    }

    /// The steps for "in order": reorder, remove, add, and tap one to make it next.
    private var orderSection: some View {
        Section {
            ForEach(Array(plan.routine.order.enumerated()), id: \.offset) { i, step in
                Button { plan.useOrder(true, next: i) } label: {
                    HStack(spacing: 12) {
                        Text("\(i + 1)").monospacedDigit().foregroundStyle(.secondary).frame(width: 20)
                        Image(systemName: step.icon).foregroundStyle(Theme.work)
                        Text(step.title).foregroundStyle(.primary).lineLimit(1)
                        Spacer()
                        if i == nextIndex {
                            Text("NEXT").font(.caption2.bold()).foregroundStyle(.black).padding(.horizontal, 6).padding(.vertical, 2)
                                .background(Theme.work, in: RoundedRectangle(cornerRadius: 5))
                        }
                    }
                }
            }
            .onMove { from, to in editOrder { $0.move(fromOffsets: from, toOffset: to) } }
            .onDelete { offsets in editOrder { $0.remove(atOffsets: offsets) } }
            Menu {
                ForEach(options(keeping: .easyWalkOrRest), id: \.self) { option in
                    Button { editOrder { $0.append(option) } } label: { Label(option.title, systemImage: option.icon) }
                }
            } label: {
                Label("Add a step", systemImage: "plus")
            }
        } header: {
            Text("The order")
        } footer: {
            Text("Tap a step to make it next. Today, the watch and the watch face show the next step. A rest step is done by resting that day.")
        }
    }

    /// Today's step.
    private var nextIndex: Int? {
        let order = plan.routine.order
        guard !order.isEmpty else { return nil }
        let today = plan.program.plan(on: .now)
        let anchor = plan.routine.anchor
        if let anchor, Calendar.current.isDateInToday(anchor.day) { return anchor.index }
        return order.firstIndex(of: today)
    }

    /// Changes the order and keeps the same step next where it's still there.
    private func editOrder(_ change: (inout [PlannedWorkout]) -> Void) {
        let current = nextIndex.map { plan.routine.order[$0] }
        var order = plan.routine.order
        change(&order)
        guard !order.isEmpty else { return }          // keep at least one step
        plan.routine.order = order
        plan.useOrder(true, next: current.flatMap { order.firstIndex(of: $0) } ?? 0)
    }

    private var weekdaySection: some View {
            Section {
                ForEach(0..<7, id: \.self) { i in
                    HStack(spacing: 12) {
                        Text(WeeklyRoutine.dayNames[i])
                        Spacer(minLength: 8)
                        // A menu with our own label: the plain Picker wraps a long name onto a second line.
                        Menu {
                            Picker(WeeklyRoutine.dayNames[i], selection: $plan.routine.days[i]) {
                                ForEach(options(keeping: plan.routine.days[i]), id: \.self) { option in
                                    Label(option.title, systemImage: option.icon).tag(option)
                                }
                            }
                        } label: {
                            let day = plan.routine.days[i]
                            HStack(spacing: 5) {
                                Image(systemName: day.icon)
                                Text(day.title).lineLimit(1).truncationMode(.tail)
                                Image(systemName: "chevron.up.chevron.down").font(.footnote.weight(.semibold))
                            }
                            .foregroundStyle(Theme.work)
                        }
                        .accessibilityLabel("\(WeeklyRoutine.dayNames[i]): \(plan.routine.days[i].title)")
                    }
                }
            } header: {
                Text("Weekly routine")
            } footer: {
                Text("Rest days don't break your streak. Reminders and the watch face follow this routine.")
            }
    }

    /// Every workout in the Library, the walks, and whatever the day has now (even a deleted video).
    private func options(keeping current: PlannedWorkout) -> [PlannedWorkout] {
        var list = store.all.map { PlannedWorkout.video($0.videoID) } + [.briskWalk, .easyWalkOrRest]
        if !list.contains(current) { list.insert(current, at: 0) }
        return list
    }
}
