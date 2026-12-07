import SwiftUI

/// The water ring: today's total against the goal (a full ring once it's met).
struct WaterRing<Center: View>: View {
    let progress: Double
    var lineWidth: CGFloat = 10
    @ViewBuilder var center: () -> Center

    var body: some View {
        ZStack {
            Circle().stroke(Theme.waterTrack, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: min(progress, 1))
                .stroke(Theme.water, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .opacity(progress > 0 ? 1 : 0)   // a zero-length round cap would still draw a dot
                .animation(.easeOut(duration: 0.4), value: progress)
            center()
        }
        .padding(lineWidth / 2)
    }
}

/// The drop used for water.
struct WaterDrop: View {
    var body: some View { Image(systemName: "drop.fill").foregroundStyle(Theme.water) }
}

extension WaterSize {
    /// A glass-like or bottle-like symbol, by size.
    var symbol: String { ml >= 500 ? "waterbottle" : "cup.and.saucer" }
}
