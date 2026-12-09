import SwiftUI

/// Settings → Water: your sizes, the daily goal and the reminders.
struct WaterSettingsView: View {
    @ObservedObject private var settings = WaterSettings.shared
    @State private var editing: WaterSize?
    @State private var adding = false

    var body: some View {
        Form {
            Section {
                ForEach(settings.plan.sizes) { size in
                    Button { editing = size } label: {
                        HStack(spacing: 12) {
                            Image(systemName: size.symbol).foregroundStyle(Theme.water).frame(width: 24)
                            Text(size.name).foregroundStyle(.primary)
                            Spacer()
                            Text(WaterFormat.amount(size.ml)).foregroundStyle(.secondary).monospacedDigit()
                            Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.tertiary)
                        }
                        .contentShape(Rectangle())
                    }
                    // Plain: the default style tints .primary text with the app's lime.
                    .buttonStyle(.plain)
                    .deleteDisabled(settings.plan.sizes.count <= 1)
                }
                .onDelete { offsets in
                    let ids = offsets.map { settings.plan.sizes[$0].id }   // before any row goes
                    ids.forEach { settings.plan.removeSize($0) }
                }
                if settings.plan.canAddSize {
                    Button { adding = true } label: {
                        Label("Add a size", systemImage: "plus").foregroundStyle(Theme.water)
                    }
                }
            } header: {
                Text("Your sizes")
            } footer: {
                Text("Up to three, each from 50 ml to 2 L. Swipe a row to delete it. The watch gets the change straight away.")
            }

            Section {
                HStack(spacing: 12) {
                    Text("Goal")
                    Spacer()
                    stepButton("minus", label: "Less") { settings.plan.stepGoal(up: false) }
                        .disabled(settings.plan.goalMl == nil)
                    Text(settings.plan.goalMl.map(WaterFormat.amount) ?? "Off")
                        .font(.title3.bold()).monospacedDigit().frame(minWidth: 64)
                    stepButton("plus", label: "More") { settings.plan.stepGoal(up: true) }
                        .disabled(settings.plan.goalMl == WaterPlan.goalRange.upperBound)
                }
            } header: {
                Text("Daily goal")
            } footer: {
                Text("Steps of 250 ml. Below 250 ml it turns Off: no ring, just today's total.")
            }

            Section {
                Toggle("Remind me", isOn: $settings.plan.reminderOn)
                if settings.plan.reminderOn {
                    Picker("How often", selection: $settings.plan.reminderMode) {
                        ForEach(WaterPlan.ReminderMode.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    switch settings.plan.reminderMode {
                    case .once:
                        DatePicker("Check at", selection: minuteBinding(get: { $0.reminderHour * 60 + $0.reminderMinute },
                                                                        set: { $0.reminderHour = $1 / 60; $0.reminderMinute = $1 % 60 }),
                                   displayedComponents: .hourAndMinute)
                    case .every:
                        everyRows
                    case .times:
                        timesRows
                    }
                    Toggle("Only if I'm behind", isOn: $settings.plan.onlyIfBehind)
                        .disabled(settings.plan.goalMl == nil)
                }
            } header: {
                Text("Reminders")
            } footer: {
                Text(reminderFooter)
            }

            if settings.plan.reminderOn, let summary = reminderSummary {
                Section("Today") { Text(summary).font(.subheadline).foregroundStyle(.secondary) }
            }

            Section {
                Label {
                    Text("Saved as Water in Apple Health, nowhere else. Water logged in other apps counts toward today's total.")
                        .font(.footnote).foregroundStyle(.secondary)
                } icon: {
                    Image(systemName: "heart.fill").foregroundStyle(Theme.heart)
                }
            }
        }
        .navigationTitle("Water")
        .sheet(item: $editing) { size in
            WaterSizeEditor(title: "Edit size", name: size.name, ml: size.ml) { name, ml in
                settings.plan.updateSize(size.id, name: name, ml: ml)
            }
        }
        .sheet(isPresented: $adding) {
            WaterSizeEditor(title: "Add a size", name: "", ml: 500) { name, ml in
                settings.plan.addSize(name: name, ml: ml)
            }
        }
    }

    @ViewBuilder private var everyRows: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Every")
            HStack(spacing: 8) {
                ForEach(WaterPlan.everyChoices, id: \.self) { minutes in
                    chip(Self.duration(minutes), on: settings.plan.reminderEveryMinutes == minutes) {
                        settings.plan.reminderEveryMinutes = minutes
                    }
                }
            }
        }
        .padding(.vertical, 4)
        DatePicker("From", selection: minuteBinding(get: { $0.reminderFromMinute }, set: { $0.reminderFromMinute = $1 }),
                   displayedComponents: .hourAndMinute)
        DatePicker("Until", selection: minuteBinding(get: { $0.reminderUntilMinute }, set: { $0.reminderUntilMinute = $1 }),
                   displayedComponents: .hourAndMinute)
    }

    @ViewBuilder private var timesRows: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Quick pick, spread from \(Self.clock(settings.plan.reminderFromMinute)) to \(Self.clock(settings.plan.reminderUntilMinute))")
                .font(.subheadline).foregroundStyle(.secondary)
            HStack(spacing: 8) {
                ForEach(WaterPlan.spreadChoices, id: \.self) { n in
                    chip("\(n)×", on: settings.plan.reminderTimes.count == n && spreadMatches(n)) {
                        settings.plan.spreadTimes(n)
                    }
                }
            }
        }
        .padding(.vertical, 4)
        // Keyed by position, not by the time: editing a time keeps its row (and its open picker).
        ForEach(settings.plan.reminderTimes.indices, id: \.self) { i in
            let minute = settings.plan.reminderTimes[i]
            DatePicker(WaterPlan.partOfDay(minute),
                       selection: minuteBinding(get: { $0.reminderTimes.indices.contains(i) ? $0.reminderTimes[i] : 0 },
                                                set: { plan, new in
                                                    guard plan.reminderTimes.indices.contains(i) else { return }
                                                    plan.reminderTimes[i] = new
                                                }),
                       displayedComponents: .hourAndMinute)
                .deleteDisabled(settings.plan.reminderTimes.count <= 1)
        }
        .onDelete { offsets in
            guard settings.plan.reminderTimes.count > offsets.count else { return }
            settings.plan.reminderTimes.remove(atOffsets: offsets)
        }
        if settings.plan.reminderTimes.count < WaterPlan.maxTimes {
            Button {
                settings.plan.addTime(nextFreeTime)
            } label: {
                Label("Add a time", systemImage: "plus").foregroundStyle(Theme.water)
            }
        }
    }

    /// An hour after the last time (or before the first), on a free slot.
    private var nextFreeTime: Int {
        let times = settings.plan.reminderTimes
        let candidates = [(times.last ?? 540) + 60, (times.first ?? 540) - 60] + Array(stride(from: 0, to: 24 * 60, by: 30))
        return candidates.first { (0..<24 * 60).contains($0) && !times.contains($0) } ?? 0
    }

    private func spreadMatches(_ n: Int) -> Bool {
        var copy = settings.plan
        copy.spreadTimes(n)
        return copy.reminderTimes == settings.plan.reminderTimes
    }

    private var reminderFooter: String {
        let plan = settings.plan
        guard plan.reminderOn else { return "No water reminders." }
        let behind = plan.goalMl == nil
            ? "Set a goal to skip the reminders you're ahead of."
            : nil
        switch plan.reminderMode {
        case .once:
            return behind ?? (plan.onlyIfBehind ? "One notification, only if you're under half your goal at that time."
                                                : "One notification every day at that time.")
        case .every, .times:
            return behind ?? (plan.onlyIfBehind
                ? "Behind means under where you'd be by then to reach your goal at the end of the day. A reminder you're ahead of is skipped, and they stop once you reach the goal."
                : "Every reminder comes until you reach your goal for the day.")
        }
    }

    /// "13 reminders, 09:00 to 21:00. Next at 13:00." for the modes with several a day.
    private var reminderSummary: String? {
        let plan = settings.plan
        guard plan.reminderMode != .once else { return nil }
        let minutes = plan.reminderMinutes
        guard let first = minutes.first, let last = minutes.last else { return "No times: “Until” is before “From”." }
        let now = Calendar.current.dateComponents([.hour, .minute], from: Date())
        let nowMinute = (now.hour ?? 0) * 60 + (now.minute ?? 0)
        let next = plan.reminders(from: Date(), todayTotalMl: WaterTracker.shared.todayMl, days: 1).first
        let count = minutes.count == 1 ? "1 reminder" : "\(minutes.count) reminders"
        var text = "\(count) a day, \(Self.clock(first)) to \(Self.clock(last)). \(minutes.filter { $0 <= nowMinute }.count) already passed"
        if let next {
            let p = Calendar.current.dateComponents([.hour, .minute], from: next.date)
            text += ", next at \(Self.clock((p.hour ?? 0) * 60 + (p.minute ?? 0)))."
        } else {
            text += ". No more today."
        }
        return text
    }

    static func clock(_ minute: Int) -> String { String(format: "%02d:%02d", minute / 60, minute % 60) }

    static func duration(_ minutes: Int) -> String {
        minutes < 60 ? "\(minutes) min" : (minutes % 60 == 0 ? "\(minutes / 60) h" : "\(Double(minutes) / 60) h")
    }

    /// A time of day in the plan (minutes after midnight) as a DatePicker binding.
    private func minuteBinding(get: @escaping (WaterPlan) -> Int, set: @escaping (inout WaterPlan, Int) -> Void) -> Binding<Date> {
        Binding {
            let m = get(settings.plan)
            return Calendar.current.date(bySettingHour: m / 60, minute: m % 60, second: 0, of: Date()) ?? Date()
        } set: { date in
            let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
            set(&settings.plan, (parts.hour ?? 0) * 60 + (parts.minute ?? 0))
        }
    }

    private func chip(_ title: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.subheadline.weight(.semibold)).lineLimit(1).fixedSize()
                .padding(.horizontal, 10).frame(height: 36)
                .background(on ? Theme.water : Theme.track, in: Capsule())
                .foregroundStyle(on ? Theme.onWater : .primary)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func stepButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.body.bold()).frame(width: 44, height: 44)
                .background(Theme.track, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// Name and amount of one size.
private struct WaterSizeEditor: View {
    let title: String
    @State var name: String
    @State var ml: Int
    let onSave: (String, Int) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name, e.g. Shaker", text: $name)
                Stepper(value: $ml, in: WaterPlan.mlRange, step: 50) {
                    LabeledContent("Amount", value: WaterFormat.amount(ml)).monospacedDigit()
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { onSave(name, ml); dismiss() }
                        .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .presentationDetents([.medium])
    }
}
