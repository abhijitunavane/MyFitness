import SwiftUI

/// Settings tab: everything that isn't a workout.
struct SettingsView: View {
    @ObservedObject private var store = WorkoutStore.shared
    @ObservedObject private var gemini = GeminiSettings.shared
    @ObservedObject private var reminders = ReminderScheduler.shared
    @ObservedObject private var log = WorkoutLog.shared
    @ObservedObject private var cues = CueSettings.shared
    @ObservedObject private var folderCopy = FolderCopy.shared
    @State private var pickingFolder = false

    private var folderFooter: String {
        if let problem = folderCopy.problem { return problem }
        var text = "Pick iCloud Drive › MyFitness: after each workout and body entry, workouts.csv, exercises.csv and body.csv are saved there. On the Mac, the MyFitness MCP server reads them, so Claude can answer questions about your log (setup: tools/mcp in the repo). The files stay in your iCloud; what Claude reads from them goes to Claude when you ask."
        if let last = folderCopy.lastWritten { text += " Last saved \(last.formatted(date: .omitted, time: .shortened))." }
        return text
    }

    @ObservedObject private var dumbbells = DumbbellSettings.shared
    var body: some View {
        NavigationStack {
            Form {
                Section("Plan") {
                    NavigationLink("Weekly routine and start date") { RoutineEditorView() }
                    NavigationLink { DumbbellSettingsView() } label: {
                        LabeledContent("My dumbbells", value: dumbbells.set.adjustable ? "Adjustable"
                                       : dumbbells.set.owned.isEmpty ? "Any"
                                       : dumbbells.set.owned.map(DumbbellWeight.number).joined(separator: ", ") + " kg")
                    }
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
                Section {
                    ShareLink(item: WorkoutCSV(records: log.records), preview: SharePreview("MyFitness workouts.csv")) {
                        Label("Export workouts as CSV", systemImage: "square.and.arrow.up")
                    }
                    Button { pickingFolder = true } label: {
                        LabeledContent("Keep a copy in", value: folderCopy.folderName ?? "Choose a folder")
                    }
                    if folderCopy.folderName != nil {
                        Button("Stop keeping a copy", role: .destructive) { folderCopy.stop() }
                    }
                } header: {
                    Text("Your data")
                } footer: {
                    Text(folderFooter)
                }
                .fileImporter(isPresented: $pickingFolder, allowedContentTypes: [.folder]) { result in
                    if case .success(let url) = result { folderCopy.choose(url) }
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
