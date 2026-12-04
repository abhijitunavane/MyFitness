import SwiftUI

/// Watch screen 3 from the design: the buttons that move the video on the phone.
/// Back is also on the Digital Crown; End closes the player on the phone, which saves the workout.
/// The same screen drives a timer workout run on the watch alone.
struct ControlsView: View {
    let isPlaying: Bool
    let isReachable: Bool
    /// Off for a timer workout on the watch: the skip list lives on the phone.
    var showsAlwaysSkip = true
    let send: (WatchCommand) -> Void

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                button(isPlaying ? "Pause" : "Play", icon: isPlaying ? "pause.fill" : "play.fill", command: .togglePlay)
                button("Skip", icon: "forward.end.fill", command: .skip, filled: true)
            }
            HStack(spacing: 6) {
                button("Back", icon: "backward.end.fill", command: .back)
                if showsAlwaysSkip { button("Always skip", icon: "eye.slash", command: .alwaysSkip) }
            }
            button("End", icon: "xmark", command: .end, tint: Theme.heart)
            if !isReachable {
                Text("iPhone not reachable").font(.system(size: 12)).foregroundStyle(Theme.muted)
            }
        }
        .disabled(!isReachable)
    }

    private func button(_ title: String, icon: String, command: WatchCommand, filled: Bool = false,
                        tint: Color = .white) -> some View {
        Button { send(command) } label: {
            VStack(spacing: 2) {
                Image(systemName: icon).font(.system(size: 15, weight: .bold))
                Text(title).font(.system(size: 12, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity).frame(height: 48)
            .foregroundStyle(filled ? Theme.background : tint)
            .background(filled ? Theme.work : Theme.surface, in: RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
    }
}

#Preview {
    ControlsView(isPlaying: true, isReachable: true, send: { _ in })
}
