import SwiftUI

/// Library tab: every video workout, its exercises, and the "always skip" list.
/// Swipe a workout to delete it; swipe an exercise to always skip it.
struct LibraryView: View {
    @ObservedObject private var store = WorkoutStore.shared
    @State private var deleting: WorkoutTimeline?
    @State private var importing = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(store.all) { t in
                        NavigationLink { WorkoutDetailView(timeline: t) } label: { VideoRow(timeline: t) }
                            .swipeActions {
                                Button("Delete", role: .destructive) { deleting = t }.tint(.red)
                            }
                    }
                } footer: {
                    if store.all.isEmpty { Text("No workouts. Restore the built-in ones below.") }
                }
                if store.hasHiddenOrEditedBuiltIns {
                    Section {
                        Button("Restore built-in workouts") { store.restoreBuiltIns() }
                    } footer: {
                        Text("Brings back the two growingannanas workouts as they shipped. Imported workouts stay.")
                    }
                }
            }
            .navigationTitle("Library")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button { importing = true } label: { Label("Add a workout", systemImage: "plus") }
                }
            }
            .sheet(isPresented: $importing) { ImportView() }
            .confirmationDialog(deleting.map { "Delete \($0.title)?" } ?? "",
                                isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                                titleVisibility: .visible, presenting: deleting) { t in
                Button("Delete workout", role: .destructive) {
                    PlanSettings.shared.routine.removeVideo(t.videoID)
                    store.delete(t.videoID)
                }
            } message: { t in
                Text(deleteMessage(t))
            }
        }
    }
}

extension LibraryView {
    private func deleteMessage(_ t: WorkoutTimeline) -> String {
        var parts: [String] = []
        let days = PlanSettings.shared.routine.dayNames(using: t.videoID)
        if !days.isEmpty {
            parts.append("\(ListFormatter.localizedString(byJoining: days)) become rest days in your routine.")
        }
        parts.append(store.isBuiltIn(t.videoID)
                     ? "You can bring it back with Restore built-in workouts. Past workouts stay in your history."
                     : "Past workouts stay in your history.")
        return parts.joined(separator: " ")
    }
}

private struct VideoRow: View {
    let timeline: WorkoutTimeline
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(timeline.title).font(.headline)
            Text("\(timeline.exerciseCount) exercises · \(timeline.videoLength.clockString)\(timeline.usesDumbbells ? " · dumbbells" : "")")
                .font(.subheadline).foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }
}

/// One video: start it, see its exercises, manage what's always skipped.
struct WorkoutDetailView: View {
    private let saved: WorkoutTimeline
    /// Opens the player straight away (the watch asked for this video).
    var startsAtOnce = false

    init(timeline: WorkoutTimeline, startsAtOnce: Bool = false) {
        self.saved = timeline
        self.startsAtOnce = startsAtOnce
    }

    /// The latest version, so an edit shows at once.
    private var timeline: WorkoutTimeline { store.timeline(saved.videoID) ?? saved }
    @ObservedObject private var skips = SkipStore.shared
    @ObservedObject private var store = WorkoutStore.shared
    @ObservedObject private var log = WorkoutLog.shared
    @State private var playing = false
    @State private var finished: WorkoutRecord?
    @State private var summary: WorkoutRecord?
    @State private var autoStarted = false
    @State private var editing = false

    var body: some View {
        let skipped = skips.skipped(timeline.videoID)
        let works = timeline.segments.filter { $0.kind == .work }
        List {
            Section {
                Button { playing = true } label: {
                    Label("Start workout", systemImage: "play.fill").font(.headline)
                }
                .foregroundStyle(Theme.work)
            }
            ForEach(blockNames, id: \.self) { name in
                Section(sectionTitle(name)) {
                    ForEach(works.filter { $0.block == name && !skipped.contains($0.exerciseNumber) }, id: \.start) { seg in
                        ExerciseRow(segment: seg)
                            .swipeActions {
                                Button("Always skip") { skips.add(seg.exerciseNumber, videoID: timeline.videoID) }
                                    .tint(.gray)
                            }
                    }
                }
            }
            if !skipped.isEmpty {
                Section {
                    ForEach(works.filter { skipped.contains($0.exerciseNumber) }, id: \.start) { seg in
                        HStack {
                            ExerciseRow(segment: seg).foregroundStyle(.secondary)
                            Button("Restore") { skips.restore(seg.exerciseNumber, videoID: timeline.videoID) }
                                .buttonStyle(.bordered).tint(Theme.work)
                        }
                    }
                } header: {
                    Text("Always skipped")
                } footer: {
                    Text("These are jumped over in every workout of this video.")
                }
            }
        }
        .navigationTitle(timeline.title)
        .toolbar {
            ToolbarItem(placement: .primaryAction) { Button("Edit") { editing = true } }
        }
        .sheet(isPresented: $editing) {
            NavigationStack {
                TimelineEditorView(draft: TimelineDraft(timeline)) { t in
                    WorkoutStore.shared.save(t, replacing: timeline)
                    editing = false
                }
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { editing = false } } }
            }
        }
        .onAppear {
            // Once: onAppear runs again when the player closes.
            if startsAtOnce, !autoStarted { autoStarted = true; playing = true }
        }
        .fullScreenCover(isPresented: $playing, onDismiss: {
            summary = finished
            finished = nil
        }) {
            PlayerView(timeline: timeline,
                       dumbbellKg: timeline.usesDumbbells ? log.lastDumbbellKg(videoID: timeline.videoID) : nil,
                       finished: $finished)
        }
        .sheet(item: $summary) { WorkoutSummaryView(id: $0.id, usesDumbbells: timeline.usesDumbbells) }
    }

    /// Block names in the order they first appear (imported workouts have no `blocks`).
    private var blockNames: [String] {
        var seen: [String] = []
        for s in timeline.segments where !seen.contains(s.block) { seen.append(s.block) }
        return seen
    }

    private func sectionTitle(_ name: String) -> String {
        guard let block = timeline.blocks.first(where: { $0.name == name }) else { return name }
        return "\(name) · \(Int(block.work)) s on / \(Int(block.rest)) s off"
    }
}

private struct ExerciseRow: View {
    let segment: Segment
    var body: some View {
        HStack {
            Text("\(segment.exerciseNumber). \(segment.name)")
            Spacer()
            Text(segment.start.clockString).foregroundStyle(.secondary).monospacedDigit()
        }
    }
}

#Preview { LibraryView().preferredColorScheme(.dark) }
