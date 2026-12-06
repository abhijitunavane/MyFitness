import SwiftUI

/// Review and fix a workout's exercises before saving: names, rounds, start times and lengths.
/// Rests are the gaps between exercises. Also offers Gemini and tap-along to fill it in.
struct TimelineEditorView: View {
    @State private var draft: TimelineDraft
    /// Called after saving.
    private let onSave: (WorkoutTimeline) -> Void
    @ObservedObject private var gemini = GeminiSettings.shared
    @Environment(\.dismiss) private var dismiss
    @State private var asking = false
    @State private var askingStatus = GeminiWaitStatus()
    @State private var askingSince = Date()
    @State private var askTask: Task<Void, Never>?
    @State private var geminiError: String?
    @State private var lengthText = ""
    @State private var tapping = false
    @State private var showPattern = false
    @State private var pattern = Pattern()

    init(draft: TimelineDraft, note: String? = nil, onSave: @escaping (WorkoutTimeline) -> Void) {
        var sorted = draft
        sorted.items = draft.sortedItems          // rows in time order, like the "To fix" numbers
        _draft = State(initialValue: sorted)
        _geminiError = State(initialValue: note)
        _lengthText = State(initialValue: draft.videoLength > 0 ? draft.videoLength.clockString : "")
        self.onSave = onSave
    }

    struct Pattern {
        var firstStart = "0:15"
        var work = 40.0
        var rest = 20.0
        var count = 10
    }

    var body: some View {
        form
            .overlay {
                if asking {
                    ZStack {
                        Color.black.opacity(0.45).ignoresSafeArea()
                        GeminiWaitingView(status: askingStatus, startedAt: askingSince) { askTask?.cancel() }
                    }
                    .transition(.opacity)
                }
            }
            .animation(.default, value: asking)
            .interactiveDismissDisabled(asking)
    }

    private var form: some View {
        Form {
            Section {
                TextField("Title", text: $draft.title)
                Toggle("Uses dumbbells", isOn: $draft.usesDumbbells)
                LabeledContent("Video length") {
                    TextField("m:ss", text: $lengthText)
                        .multilineTextAlignment(.trailing).keyboardType(.numbersAndPunctuation)
                        .onChange(of: lengthText) { _, t in draft.videoLength = Double(clock: t) ?? 0 }
                }
            }
            Section {
                Button { tapping = true } label: { Label("Tap along with the video", systemImage: "hand.tap") }
                Button { askTask = Task { await askGemini() } } label: {
                    Label("Ask Gemini to watch it", systemImage: "sparkles")
                }
                .disabled(asking || !gemini.hasKey)
                Button { showPattern.toggle() } label: { Label("Fill in a regular pattern", systemImage: "square.grid.3x1.below.line.grid.1x2") }
                if showPattern { patternEditor }
                if let geminiError { Text(geminiError).font(.footnote).foregroundStyle(.red) }
            } footer: {
                if !gemini.hasKey { Text("Add a Gemini key in Settings to let Gemini build the plan.") }
            }
            Section {
                ForEach($draft.items) { $item in ItemRow(item: $item) }
                    .onDelete { draft.items.remove(atOffsets: $0) }
                Button {
                    let last = draft.sortedItems.last
                    let start = last.map { $0.end + 10 } ?? 0
                    draft.items.append(DraftItem(name: "", start: start, duration: last?.duration ?? 40,
                                                 block: last?.block ?? "Workout"))
                } label: { Label("Add exercise", systemImage: "plus") }
            } header: {
                Text("\(draft.items.count) exercises")
            } footer: {
                Text("Times are where each exercise starts in the video. Gaps between exercises are rests.")
            }
            let problems = draft.problems
            if !problems.isEmpty, !draft.items.isEmpty {
                Section("To fix") {
                    ForEach(problems, id: \.self) { Text($0.message).foregroundStyle(.orange) }
                }
            }
        }
        .navigationTitle("Workout plan")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    guard let t = draft.timeline else { return }
                    onSave(t)
                }
                .disabled(draft.timeline == nil)
            }
        }
        .fullScreenCover(isPresented: $tapping) {
            TapAlongView(videoID: draft.videoID, names: draft.sortedItems.map(\.name)) { items, endTime in
                if !items.isEmpty { draft.items = items.sorted { $0.start < $1.start } }
                if draft.videoLength <= 0 { lengthText = endTime.clockString }
            }
        }
    }

    private var patternEditor: some View {
        Group {
            LabeledContent("First exercise at") {
                TextField("0:15", text: $pattern.firstStart)
                    .multilineTextAlignment(.trailing).keyboardType(.numbersAndPunctuation)
            }
            Stepper("Work \(Int(pattern.work)) s", value: $pattern.work, in: 5...600, step: 5)
            Stepper("Rest \(Int(pattern.rest)) s", value: $pattern.rest, in: 0...300, step: 5)
            Stepper("\(pattern.count) exercises", value: $pattern.count, in: 1...100)
            Button("Apply") {
                draft.fillPattern(firstStart: Double(clock: pattern.firstStart) ?? 0,
                                  work: pattern.work, rest: pattern.rest, count: pattern.count)
                showPattern = false
            }
        }
    }

    private func askGemini() async {
        guard let key = gemini.key else { return }
        askingStatus = GeminiWaitStatus()
        askingSince = Date()
        geminiError = nil
        asking = true
        defer { asking = false; askTask = nil }
        do {
            let result = try await GeminiTimelineClient.fetchDraft(
                videoID: draft.videoID, apiKey: key, model: gemini.model,
                videoLength: draft.videoLength, fallbackTitle: draft.title,
                onProgress: { askingStatus.apply($0) })
            if Task.isCancelled { return }
            if result.items.isEmpty {
                geminiError = "Gemini found no exercises in this video."
            } else {
                draft.items = result.sortedItems
                draft.usesDumbbells = result.usesDumbbells || draft.usesDumbbells
                if draft.title.isEmpty || draft.title == "Video workout" { draft.title = result.title }
                geminiError = nil
            }
        } catch {
            if !Task.isCancelled { geminiError = error.localizedDescription }
        }
    }
}

private struct ItemRow: View {
    @Binding var item: DraftItem
    @State private var startText = ""
    @State private var lengthText = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            TextField("Exercise name", text: $item.name).font(.headline)
            HStack {
                TextField("Round", text: $item.block).font(.caption).foregroundStyle(.secondary)
                Spacer()
                TextField("start", text: $startText)
                    .frame(width: 60).multilineTextAlignment(.trailing).keyboardType(.numbersAndPunctuation)
                    .onChange(of: startText) { _, t in if let v = Double(clock: t) { item.start = v } }
                Text("for").foregroundStyle(.secondary)
                TextField("s", text: $lengthText)
                    .frame(width: 44).multilineTextAlignment(.trailing).keyboardType(.numberPad)
                    .onChange(of: lengthText) { _, t in if let v = Double(t) { item.duration = v } }
                Text("s").foregroundStyle(.secondary)
            }
            .font(.subheadline.monospacedDigit())
        }
        .onAppear { sync() }
        .onChange(of: item.start) { _, _ in if Double(clock: startText) != item.start { startText = item.start.clockString } }
        .onChange(of: item.duration) { _, _ in if Double(lengthText) != item.duration { lengthText = String(Int(item.duration.rounded())) } }
    }

    private func sync() {
        startText = item.start.clockString
        lengthText = String(Int(item.duration.rounded()))
    }
}
