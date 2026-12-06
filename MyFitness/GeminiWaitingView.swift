import SwiftUI

/// What's on screen while Gemini watches a video: what is happening, how long it has taken so
/// far, which model is being asked (it changes when one is busy), how it's going, and a way out.
/// The screen stays on meanwhile: iOS drops the connection if the phone locks.
struct GeminiWaitingView: View {
    let status: GeminiWaitStatus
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
                Text("It notes each exercise and when it starts. A 20–30 minute workout usually takes one to two minutes. Keep MyFitness open; the screen stays on.")
                    .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }

            TimelineView(.periodic(from: startedAt, by: 1)) { context in
                VStack(spacing: 6) {
                    Text(max(0, context.date.timeIntervalSince(startedAt)).clockString)
                        .font(.system(size: 40, weight: .bold, design: .rounded)).monospacedDigit()
                    if let line = status.line(now: context.date) {
                        Text(line).font(.subheadline.weight(.medium))
                            .foregroundStyle(status.retryAt == nil ? Theme.work : Theme.rest)
                            .monospacedDigit()
                    }
                }
            }

            if let model = status.model {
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
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }
}

#Preview {
    ZStack {
        Color.black.ignoresSafeArea()
        GeminiWaitingView(status: GeminiWaitStatus(model: "gemini-3.5-flash-lite", found: 7),
                          startedAt: .now.addingTimeInterval(-42), onCancel: {})
    }
    .preferredColorScheme(.dark)
}
