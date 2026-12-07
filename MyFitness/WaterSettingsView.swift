import SwiftUI

/// Settings → Water: your sizes, the daily goal and the afternoon reminder.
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
                Toggle("Nudge me if I'm behind", isOn: $settings.plan.reminderOn)
                    .disabled(settings.plan.goalMl == nil)
                if settings.plan.reminderOn, settings.plan.goalMl != nil {
                    DatePicker("Check at", selection: reminderTime, displayedComponents: .hourAndMinute)
                }
            } header: {
                Text("Reminder")
            } footer: {
                Text(settings.plan.goalMl == nil
                     ? "Set a goal to get a reminder."
                     : "One notification, only if you're under half your goal at that time.")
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

    private var reminderTime: Binding<Date> {
        Binding {
            Calendar.current.date(bySettingHour: settings.plan.reminderHour, minute: settings.plan.reminderMinute,
                                  second: 0, of: Date()) ?? Date()
        } set: { date in
            let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
            settings.plan.reminderHour = parts.hour ?? 15
            settings.plan.reminderMinute = parts.minute ?? 0
        }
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
