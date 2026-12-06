import SwiftUI

/// "+" in the Library: paste a YouTube link, the app reads the video's chapters (or asks
/// Gemini), and the plan opens in the editor to check before saving.
struct ImportView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = WorkoutStore.shared
    @ObservedObject private var gemini = GeminiSettings.shared
    @State private var link = ""
    @State private var stage: Stage = .link
    @State private var draft: TimelineDraft?
    @State private var note: String?
    @State private var watchingStatus = GeminiWaitStatus()
    @State private var watchingSince = Date()
    @State private var readTask: Task<Void, Never>?

    enum Stage: Equatable { case link, reading(String), watching, editing }

    var body: some View {
        NavigationStack {
            Group {
                switch stage {
                case .link: linkForm
                case .reading(let what): VStack(spacing: 12) { ProgressView(); Text(what).foregroundStyle(.secondary) }
                case .watching: GeminiWaitingView(status: watchingStatus, startedAt: watchingSince) { readTask?.cancel() }
                case .editing:
                    if let draft {
                        TimelineEditorView(draft: draft, note: note) { t in
                            store.save(t, replacing: store.timeline(t.videoID))
                            dismiss()
                        }
                    }
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
    }

    private var linkForm: some View {
        Form {
            Section {
                TextField("YouTube link", text: $link)
                    .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                Button("Paste") { link = UIPasteboard.general.string ?? link }
            } footer: {
                if !link.isEmpty, VideoLink.id(from: link) == nil {
                    Text("That isn't a YouTube video link.").foregroundStyle(.orange)
                } else if let id = VideoLink.id(from: link), store.timeline(id) != nil {
                    Text("This video is already in your Library. Continuing replaces its plan.")
                } else {
                    Text("The app reads the video's chapter list. Without one, \(gemini.hasKey ? "Gemini watches the video" : "you can tap along or type the plan").")
                }
            }
            Section {
                Button("Next") { readTask = Task { await read() } }.disabled(VideoLink.id(from: link) == nil)
            }
        }
        .navigationTitle("Add a workout")
    }

    private func read() async {
        guard let id = VideoLink.id(from: link) else { return }
        stage = .reading("Reading the video…")
        let info = await VideoInfoFetcher.fetch(id)
        let chapters = ChapterParser.draftItems(from: ChapterParser.chapters(in: info.description), videoLength: info.length)
        var result = TimelineDraft(videoID: id, title: info.title, videoLength: info.length,
                                   usesDumbbells: info.title.localizedCaseInsensitiveContains("dumbbell")
                                       || info.title.localizedCaseInsensitiveContains("weights"),
                                   items: chapters)
        if chapters.isEmpty, let key = gemini.key {
            watchingStatus = GeminiWaitStatus()
            watchingSince = Date()
            stage = .watching
            do {
                let g = try await GeminiTimelineClient.fetchDraft(videoID: id, apiKey: key, model: gemini.model,
                                                                  videoLength: info.length, fallbackTitle: info.title,
                                                                  onProgress: { watchingStatus.apply($0) })
                result.items = g.items
                result.usesDumbbells = result.usesDumbbells || g.usesDumbbells
                if g.items.isEmpty { note = "Gemini found no exercises in this video." }
            } catch {
                // Cancelled: open the editor with no plan, so tap-along and the pattern are a tap away.
                note = Task.isCancelled ? nil : error.localizedDescription
            }
        } else if chapters.isEmpty {
            note = "This video has no chapter list. Tap along, fill in a pattern, or add the exercises."
        }
        draft = result
        stage = .editing
    }
}
