import SwiftUI

/// Plays the video and records where exercises start and stop as the user taps along.
struct TapAlongView: View {
    let videoID: String
    /// Names already known, used in order for the exercises tapped.
    let names: [String]
    /// The recorded exercises and the time recording stopped.
    let onDone: ([DraftItem], Double) -> Void
    @Environment(\.dismiss) private var dismiss
    @StateObject private var clock = PlaybackClock()
    @State private var recorder = TapAlongRecorder()
    @State private var nextName = ""
    private let ticker = Timer.publish(every: 0.25, on: .main, in: .common).autoconnect()

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                YouTubePlayerView(videoID: videoID, clock: clock).aspectRatio(16 / 9, contentMode: .fit)
                Text(clock.time.clockString).font(.system(size: 40, weight: .bold, design: .rounded)).monospacedDigit()
                let items = recorder.items(endingAt: clock.time)
                Text(recorder.inExercise ? "Exercise \(items.count) running" : "\(items.count) exercises so far")
                    .foregroundStyle(.secondary)
                TextField("Name of the next exercise (optional)", text: $nextName)
                    .textFieldStyle(.roundedBorder).padding(.horizontal)
                HStack(spacing: 16) {
                    big("Exercise", color: Theme.work) {
                        recorder.tap(.work, at: clock.time, name: nextName.isEmpty ? defaultName(items.count) : nextName)
                        nextName = ""
                    }
                    big("Rest", color: Theme.rest) { recorder.tap(.rest, at: clock.time) }
                }
                .padding(.horizontal)
                HStack {
                    Button("Undo") { recorder.undo() }.disabled(recorder.isEmpty)
                    Spacer()
                    Button(clock.isPlaying ? "Pause" : "Play") { clock.togglePlay() }
                    Spacer()
                    Button("Back 10 s") { clock.seek(to: max(0, clock.time - 10)) }
                }
                .padding(.horizontal)
                Text("Tap Exercise when one starts and Rest when it stops. Going back and tapping again re-records from there.")
                    .font(.footnote).foregroundStyle(.secondary).padding(.horizontal)
                Spacer()
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        onDone(recorder.items(endingAt: clock.time), clock.time)
                        dismiss()
                    }
                }
            }
            .onReceive(ticker) { clock.tick(now: $0) }
            .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
            .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        }
        .preferredColorScheme(.dark)
    }

    private func defaultName(_ index: Int) -> String? { index < names.count && !names[index].isEmpty ? names[index] : nil }

    private func big(_ title: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.title2.bold()).frame(maxWidth: .infinity, minHeight: 90)
        }
        .buttonStyle(.borderedProminent).tint(color).foregroundStyle(.black)
    }
}
