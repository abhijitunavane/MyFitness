import SwiftUI

/// What's on screen while Gemini watches a video: what is happening, how long it has taken so
/// far, which model is being asked (it changes when one is busy), and a way out.
struct GeminiWaitingView: View {
    let model: String?
    let startedAt: Date
    let onCancel: () -> Void
    @State private var pulse = false

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "sparkles")
                .font(.system(size: 44, weight: .semibold))
                .foregroundStyle(Theme.work)
                .scaleEffect(pulse ? 1.12 : 0.92)
                .opacity(pulse ? 1 : 0.6)
                .animation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true), value: pulse)
                .onAppear { pulse = true }

            VStack(spacing: 6) {
                Text("Gemini is watching the video").font(.title3.bold())
                Text("It notes each exercise and when it starts. A 20–30 minute workout usually takes one to two minutes.")
                    .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }

            TimelineView(.periodic(from: startedAt, by: 1)) { context in
                Text(max(0, context.date.timeIntervalSince(startedAt)).clockString)
                    .font(.system(size: 40, weight: .bold, design: .rounded)).monospacedDigit()
            }

            if let model {
                Text(model).font(.caption).foregroundStyle(.secondary)
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(.quaternary, in: Capsule())
                    .contentTransition(.opacity)
                    .animation(.default, value: model)
            }

            Button("Cancel", role: .cancel, action: onCancel)
                .buttonStyle(.bordered).tint(Theme.work).padding(.top, 4)
        }
        .padding(28)
        .frame(maxWidth: 360)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24))
        .padding()
    }
}

#Preview {
    ZStack {
        Color.black.ignoresSafeArea()
        GeminiWaitingView(model: "gemini-3.5-flash-lite", startedAt: .now.addingTimeInterval(-42), onCancel: {})
    }
    .preferredColorScheme(.dark)
}
