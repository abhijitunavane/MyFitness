import CoreGraphics
import Foundation
import SwiftUI

/// Which body the map draws: picked once, or read from Health.
enum BodySex: String, CaseIterable, Codable, Hashable {
    case male, female
    var title: String { self == .male ? "Male" : "Female" }
}

/// The shape of the drawn body. `build` −0.5 (BMI 17) … 0 (BMI 22) … 1 (BMI 37); `belly` 0 … 1 from
/// the waist-to-height ratio. The same numbers always give the same body.
struct BodyShape: Codable, Hashable {
    var build: Double
    var belly: Double

    static let reference = BodyShape(build: 0, belly: 0)

    init(build: Double, belly: Double) {
        self.build = build
        self.belly = belly
    }

    init(bmi: Double, waistToHeight: Double?) {
        let b = bmi >= 22 ? (bmi - 22) / 15 : (bmi - 22) / 10
        build = min(1, max(-0.5, b))
        if let waistToHeight {
            belly = min(1, max(0, (waistToHeight - 0.45) / 0.2))
        } else {
            belly = min(1, max(0, build * 1.2))
        }
    }

    /// The shape on a day: the weight nearest it within 14 days, the waist nearest it within 30.
    static func on(_ date: Date, entries: [BodyEntry], heightCm: Double?) -> BodyShape? {
        guard let heightCm, heightCm > 0,
              let weight = nearest(.weight, to: date, within: 14, in: entries) else { return nil }
        let waist = nearest(.waist, to: date, within: 30, in: entries)
        return BodyShape(bmi: BMI.value(weightKg: weight.value, heightCm: heightCm),
                         waistToHeight: waist.map { $0.value / heightCm })
    }

    /// The first weigh-in, when a later one is at least 14 days after it; else there's no "before".
    static func beforeDate(entries: [BodyEntry]) -> Date? {
        let weights = entries.filter { $0.kind == .weight }.map(\.date).sorted()
        guard let first = weights.first, let last = weights.last,
              last.timeIntervalSince(first) >= 14 * 86_400 else { return nil }
        return first
    }

    private static func nearest(_ kind: BodyEntry.Kind, to date: Date, within days: Double, in entries: [BodyEntry]) -> BodyEntry? {
        entries.filter { $0.kind == kind && abs($0.date.timeIntervalSince(date)) <= days * 86_400 }
            .min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) }
    }
}

/// The 2D body: point loops for the outline and each muscle region, front and back, male and female,
/// in a 200 × 430 box. Warped by sex and shape, then drawn as smooth closed curves.
struct BodyArt: Decodable {
    enum Facing: String, CaseIterable { case front, back }
    enum Group: String, Decodable { case torso, arm }

    struct Part: Decodable {
        var group: Group
        var points: [CGPoint]
        private enum CodingKeys: String, CodingKey { case group, points }
        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            group = try c.decode(Group.self, forKey: .group)
            points = try BodyArt.points(c, .points)
        }
    }

    struct Region: Decodable {
        var muscle: MuscleID
        var group: Group
        var points: [CGPoint]
        /// Few points: straight edges, not a curve.
        var sharp: Bool
        private enum CodingKeys: String, CodingKey { case muscle, group, points, sharp }
        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            muscle = try c.decode(MuscleID.self, forKey: .muscle)
            group = try c.decode(Group.self, forKey: .group)
            points = try BodyArt.points(c, .points)
            sharp = try c.decodeIfPresent(Bool.self, forKey: .sharp) ?? false
        }
    }

    private struct Views: Decodable { var front: [Region]; var back: [Region] }
    private struct Profiles: Decodable { var male: [[Double]]; var female: [[Double]] }

    let size: CGSize
    let silhouette: [Part]
    private let male: Views
    private let female: Views
    private let sexProfile: Profiles
    private let build: Profiles
    private let belly: Profiles

    private enum CodingKeys: String, CodingKey { case size, silhouette, male, female, sexProfile, build, belly }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let s = try c.decode([CGFloat].self, forKey: .size)
        guard s.count == 2 else {
            throw DecodingError.dataCorruptedError(forKey: .size, in: c, debugDescription: "size needs width and height")
        }
        size = CGSize(width: s[0], height: s[1])
        silhouette = try c.decode([Part].self, forKey: .silhouette)
        male = try c.decode(Views.self, forKey: .male)
        female = try c.decode(Views.self, forKey: .female)
        sexProfile = try c.decode(Profiles.self, forKey: .sexProfile)
        build = try c.decode(Profiles.self, forKey: .build)
        belly = try c.decode(Profiles.self, forKey: .belly)
    }

    /// `[[x, y], …]`; a point without two numbers is an error, not a crash.
    fileprivate static func points<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ key: K) throws -> [CGPoint] {
        try c.decode([[CGFloat]].self, forKey: key).map { p in
            guard p.count == 2 else {
                throw DecodingError.dataCorruptedError(forKey: key, in: c, debugDescription: "a point needs x and y")
            }
            return CGPoint(x: p[0], y: p[1])
        }
    }

    static func bundled(bundle: Bundle = .main) -> BodyArt? {
        guard let url = bundle.url(forResource: "BodyArt", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(BodyArt.self, from: data)
    }

    static let shared: BodyArt? = bundled()

    func regions(_ sex: BodySex, _ facing: Facing) -> [Region] {
        let v = sex == .male ? male : female
        return facing == .front ? v.front : v.back
    }

    // MARK: warp

    private static func band(_ y: Double, _ pts: [[Double]]) -> Double {
        guard let first = pts.first, let last = pts.last else { return 0 }
        if y <= first[0] { return first[1] }
        for (a, b) in zip(pts, pts.dropFirst()) where y <= b[0] {
            return a[1] + (b[1] - a[1]) * (y - a[0]) / (b[0] - a[0])
        }
        return last[1]
    }

    private func profile(_ p: Profiles, _ sex: BodySex) -> [[Double]] { sex == .male ? p.male : p.female }

    /// How much wider than drawn the body is at height `y`.
    func width(sex: BodySex, shape: BodyShape, y: Double) -> Double {
        Self.band(y, profile(sexProfile, sex))
            * (1 + shape.build * Self.band(y, profile(build, sex)) + shape.belly * Self.band(y, profile(belly, sex)))
    }

    /// Torso parts widen around the midline; arms keep their own width around their axis and move out
    /// with the shoulders.
    func warp(_ points: [CGPoint], group: Group, sex: BodySex, shape: BodyShape) -> [CGPoint] {
        if sex == .male && shape == .reference { return points }
        let mid = Double(size.width) / 2
        return points.map { p in
            let x = Double(p.x), y = Double(p.y)
            switch group {
            case .torso:
                return CGPoint(x: mid + (x - mid) * width(sex: sex, shape: shape, y: y), y: y)
            case .arm:
                let axis = x < mid ? 48.0 : 152.0
                let armWidth = (sex == .female ? 0.9 : 1) * (1 + shape.build * 0.4)
                let shoulders = width(sex: sex, shape: BodyShape(build: shape.build, belly: shape.belly * 0.4), y: 86)
                let movedAxis = mid + (axis - mid) * shoulders
                return CGPoint(x: movedAxis + (x - axis) * armWidth, y: y)
            }
        }
    }

    /// A closed Catmull-Rom curve through the points (straight edges when `sharp` or under 5 points).
    static func smoothPath(_ pts: [CGPoint], sharp: Bool = false) -> Path {
        var path = Path()
        guard let first = pts.first else { return path }
        path.move(to: first)
        if sharp || pts.count < 5 {
            for p in pts.dropFirst() { path.addLine(to: p) }
            path.closeSubpath()
            return path
        }
        let n = pts.count
        for i in 0..<n {
            let p0 = pts[(i - 1 + n) % n], p1 = pts[i], p2 = pts[(i + 1) % n], p3 = pts[(i + 2) % n]
            let c1 = CGPoint(x: p1.x + (p2.x - p0.x) / 6, y: p1.y + (p2.y - p0.y) / 6)
            let c2 = CGPoint(x: p2.x - (p3.x - p1.x) / 6, y: p2.y - (p3.y - p1.y) / 6)
            path.addCurve(to: p2, control1: c1, control2: c2)
        }
        path.closeSubpath()
        return path
    }
}
