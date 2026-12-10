import SwiftUI

/// The colours of the 2D map: lime steps over the body's graphite for levels 1–4; untrained muscles
/// are dark with a dashed outline. Matches the approved design.
enum MuscleMapColors {
    static let body = Color(red: 0x2A / 255, green: 0x2B / 255, blue: 0x30 / 255)
    static let edge = Color(red: 0x3A / 255, green: 0x3B / 255, blue: 0x42 / 255)
    static let untrained = Color(red: 0x21 / 255, green: 0x22 / 255, blue: 0x26 / 255)
    static let untrainedOutline = Color(red: 0x5A / 255, green: 0x5B / 255, blue: 0x63 / 255)
    static let helper = Color(red: 0x5B / 255, green: 0x9B / 255, blue: 0xFF / 255)
    private static let steps: [Double] = [0, 0.32, 0.55, 0.78, 1]

    /// Lime mixed over the body colour by level.
    static func fill(level: Int) -> Color {
        guard level > 0 else { return untrained }
        let t = steps[min(4, level)]
        func mix(_ bg: Double, _ c: Double) -> Double { (bg + (c - bg) * t) / 255 }
        return Color(red: mix(0x2A, 0xC6), green: mix(0x2B, 0xF4), blue: mix(0x30, 0x32))
    }
}

/// One side of the body with each muscle coloured by level (0–4).
struct BodyMapView: View {
    var art: BodyArt
    var facing: BodyArt.Facing
    var sex: BodySex = .male
    var shape: BodyShape = .reference
    var levels: [MuscleID: Int]
    /// Muscles drawn in blue (helpers of a single exercise), over their level.
    var helpers: Set<MuscleID> = []
    var highlighted: MuscleID? = nil

    var body: some View {
        Canvas { context, size in
            let scale = min(size.width / art.size.width, size.height / art.size.height)
            let dx = (size.width - art.size.width * scale) / 2
            let dy = (size.height - art.size.height * scale) / 2
            context.translateBy(x: dx, y: dy)
            context.scaleBy(x: scale, y: scale)
            for part in art.silhouette {
                let path = BodyArt.smoothPath(art.warp(part.points, group: part.group, sex: sex, shape: shape))
                context.fill(path, with: .color(MuscleMapColors.body))
                context.stroke(path, with: .color(MuscleMapColors.edge), lineWidth: 0.8)
            }
            for r in art.regions(sex, facing) {
                let path = BodyArt.smoothPath(art.warp(r.points, group: r.group, sex: sex, shape: shape), sharp: r.sharp)
                let level = levels[r.muscle] ?? 0
                if helpers.contains(r.muscle) && level == 0 {
                    context.fill(path, with: .color(MuscleMapColors.helper.opacity(0.85)))
                } else {
                    context.fill(path, with: .color(MuscleMapColors.fill(level: level)))
                    if level == 0 {
                        context.stroke(path, with: .color(MuscleMapColors.untrainedOutline),
                                       style: StrokeStyle(lineWidth: 1, dash: [2.5, 2]))
                    }
                }
                if highlighted == r.muscle {
                    context.stroke(path, with: .color(.white), lineWidth: 1.6)
                }
            }
        }
        .aspectRatio(art.size.width / art.size.height, contentMode: .fit)
        .accessibilityElement()
        .accessibilityLabel(Self.accessibilityText(facing: facing, levels: levels))
    }

    /// "Body, front. Worked most: Quads, Glutes. Not trained: Forearms."
    static func accessibilityText(facing: BodyArt.Facing, levels: [MuscleID: Int]) -> String {
        let most = MuscleID.allCases.filter { (levels[$0] ?? 0) >= 3 }.map(\.title)
        let none = MuscleID.allCases.filter { (levels[$0] ?? 0) == 0 }.map(\.title)
        var parts = [facing == .front ? "Body, front" : "Body, back"]
        if !most.isEmpty { parts.append("Worked most: " + most.joined(separator: ", ")) }
        if !none.isEmpty { parts.append("Not trained: " + none.joined(separator: ", ")) }
        return parts.joined(separator: ". ")
    }
}
