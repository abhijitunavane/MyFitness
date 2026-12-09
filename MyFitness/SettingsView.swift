import SwiftUI

/// Settings tab: everything that isn't a workout.
struct SettingsView: View {
    @ObservedObject private var store = WorkoutStore.shared
    @ObservedObject private var gemini = GeminiSettings.shared
    @ObservedObject private var reminders = ReminderScheduler.shared
    @ObservedObject private var log = WorkoutLog.shared
    @ObservedObject private var cues = CueSettings.shared

    var body: some View {
        NavigationStack {
            Form {
                Section("Plan") {
                    NavigationLink("Weekly routine and start date") { RoutineEditorView() }
                    NavigationLink { ReminderSettingsForm() } label: {
                        LabeledContent("Reminders", value: reminders.isEnabled ? String(format: "%d:%02d", reminders.time.hour, reminders.time.minute) : "Off")
                    }
                }
                Section {
                    NavigationLink { WaterSettingsView() } label: {
                        Label { Text("Water") } icon: { Image(systemName: "drop.fill").foregroundStyle(Theme.water) }
                    }
                }
                Section {
                    Toggle("Spoken cues on the watch", isOn: $cues.speech)
                    Toggle("Taps on the watch", isOn: $cues.haptics)
                    Toggle("Lower music for cues", isOn: $cues.duckMusic)
                } header: {
                    Text("Coaching cues")
                } footer: {
                    Text("A 3-2-1 countdown, the exercise's name and \"Rest, next …\", spoken by the watch and tapped on your wrist. Music from other apps dips while a cue is spoken.")
                }
                Section {
                    NavigationLink { GeminiSettingsView() } label: {
                        LabeledContent("Gemini", value: gemini.hasKey ? "Key saved" : "No key")
                    }
                    Button("Restore built-in workouts") { store.restoreBuiltIns() }
                        .disabled(!store.hasHiddenOrEditedBuiltIns)
                } header: {
                    Text("Workouts")
                } footer: {
                    Text("Gemini builds a plan for a video without chapters. Restoring brings back the built-in workouts as they shipped; imported ones stay.")
                }
                Section("Data") {
                    ShareLink(item: WorkoutCSV(records: log.records), preview: SharePreview("MyFitness workouts.csv")) {
                        Label("Export workouts as CSV", systemImage: "square.and.arrow.up")
                    }
                }
                Section {
                    LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
                } footer: {
                    Text("MyFitness by abhicodes. Your data stays on your iPhone, your watch and in the Health app.")
                }
            }
            .navigationTitle("Settings")
        }
    }
}
