import SwiftUI

/// Watch screen 3 from the design: the buttons that move the video on the phone.
/// "Always skip" and "End" come with later steps.
struct ControlsView: View {
    let isPlaying: Bool
    let isReachable: Bool
    let send: (WatchCommand) -> Void

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                button(isPlaying ? "Pause" : "Play", icon: isPlaying ? "pause.fill" : "play.fill", command: .togglePlay)
                button("Skip", icon: "forward.end.fill", command: .skip, filled: true)
            }
            button("Back", icon: "backward.end.fill", command: .back)
            if !isReachable {
                Text("iPhone not reachable").font(.system(size: 12)).foregroundStyle(Theme.muted)
            }
        }
        .disabled(!isReachable)
    }

    private func button(_ title: String, icon: String, command: WatchCommand, filled: Bool = false) -> some View {
        Button { send(command) } label: {
            VStack(spacing: 2) {
                Image(systemName: icon).font(.system(size: 18, weight: .bold))
                Text(title).font(.system(size: 13, weight: .semibold))
            }
            .frame(maxWidth: .infinity).frame(height: 56)
            .foregroundStyle(filled ? Theme.background : .white)
            .background(filled ? Theme.work : Theme.surface, in: RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
    }
}

#Preview {
    ControlsView(isPlaying: true, isReachable: true) { _ in }
}
