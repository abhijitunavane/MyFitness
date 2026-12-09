import SwiftUI

/// Pick what to do on each day of the week, and when the program started.
struct RoutineEditorView: View {
    @ObservedObject private var plan = PlanSettings.shared
    @ObservedObject private var store = WorkoutStore.shared

    var body: some View {
        Form {
            Section {
                Picker("Routine", selection: Binding(get: { plan.routine.mode == .inOrder },
                                                     set: { plan.useOrder($0, next: todaysStepIndex, trainedToday: trainedToday) })) {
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
                Button { plan.useOrder(true, next: i, trainedToday: trainedToday) } label: {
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
            .onMove { from, to in editOrder(move: (from, to)) }
            .onDelete { offsets in editOrder(delete: offsets) }
            Menu {
                ForEach(options(keeping: .easyWalkOrRest), id: \.self) { option in
                    Button { editOrder(append: option) } label: { Label(option.title, systemImage: option.icon) }
                }
            } label: {
                Label("Add a step", systemImage: "plus")
            }
        } header: {
            Text("The order")
        } footer: {
            Text("Tap a step to make it next (tomorrow's, if you've already trained today). Today, the watch and the watch face show the next step; a rest step is done by resting that day. Until you open MyFitness on the iPhone after a missed day, the watch face and reminders assume nothing was missed.")
        }
    }

    @ObservedObject private var log = WorkoutLog.shared

    private var trainedToday: Bool { !log.records(on: .now).isEmpty }

    /// The step marked NEXT: the one the anchor gives (counted on from its day), by position.
    private var nextIndex: Int? {
        let n = plan.routine.order.count
        guard n > 0, plan.routine.mode == .inOrder else { return nil }
        let anchor = plan.routine.anchor ?? RotationAnchor(day: plan.start, index: 0)
        let cal = Calendar.current
        var days = cal.dateComponents([.day], from: cal.startOfDay(for: anchor.day), to: cal.startOfDay(for: .now)).day ?? 0
        if trainedToday { days += 1 }                  // today's is done: the next is tomorrow's
        return ((anchor.index + days) % n + n) % n
    }

    /// Where "In order" starts when switched on: today's weekday's place in the order.
    private var todaysStepIndex: Int { (Calendar.current.component(.weekday, from: .now) + 5) % 7 }

    private func editOrder(move: (IndexSet, Int)? = nil, delete: IndexSet? = nil, append: PlannedWorkout? = nil) {
        var order = plan.routine.order
        if let move { order.move(fromOffsets: move.0, toOffset: move.1) }
        if let delete { order.remove(atOffsets: delete) }
        if let append { order.append(append) }
        guard !order.isEmpty else { return }          // keep at least one step
        let next = nextIndex.map { current in
            Rotation.follow(next: current, count: plan.routine.order.count) { positions in
                if let move { positions.move(fromOffsets: move.0, toOffset: move.1) }
                if let delete { positions.remove(atOffsets: delete) }
                if append != nil { positions.append(positions.count) }
            }
        } ?? 0
        plan.routine.order = order
        plan.useOrder(true, next: next, trainedToday: trainedToday)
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
