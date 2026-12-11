import Foundation
import Testing
import simd

private final class Body3DToken {}
private let bundle = Bundle(for: Body3DToken.self)

@Suite("3D body")
struct Body3DTests {
    static let male = try! Body3DMesh.bundled(.male, bundle: bundle)
    static let female = try! Body3DMesh.bundled(.female, bundle: bundle)

    @Test("Both bodies load as whole triangle meshes", arguments: [BodySex.male, .female])
    func loads(sex: BodySex) throws {
        let mesh = sex == .male ? Self.male : Self.female
        #expect(mesh.positions.count > 10_000)
        #expect(mesh.positions.count == mesh.muscles.count)
        #expect(mesh.positions.count == mesh.strengths.count)
        #expect(mesh.indices.count % 3 == 0)
        #expect(mesh.indices.allSatisfy { Int($0) < mesh.positions.count })
        #expect(mesh.triangleCount <= 120_000)
        let ys = mesh.positions.map(\.y)
        let height = ys.max()! - ys.min()!
        #expect(height > 1.5 && height < 2.0)
        // Front is +Z: the toes stick out further forward than the heels go back.
        #expect(mesh.positions.filter { $0.y < 0.05 }.map(\.z).max()! > 0.08)
    }

    @Test("Every muscle has its own region on both bodies", arguments: [BodySex.male, .female])
    func everyMuscle(sex: BodySex) {
        let mesh = sex == .male ? Self.male : Self.female
        for muscle in MuscleID.allCases {
            let core = zip(mesh.muscles, mesh.strengths).filter { $0.0 == muscle && $0.1 > 0.5 }.count
            #expect(core >= 20, "\(muscle) has \(core) core vertices")
        }
    }

    @Test("The shape deltas are there and move the body")
    func deltas() {
        for shape in Body3DMesh.Morph.allCases {
            #expect(Self.male.deltas[shape]?.count == Self.male.positions.count)
            #expect((Self.male.deltas[shape] ?? []).contains { simd_length($0) > 0.005 })
        }
        #expect(Self.male.positions(for: .reference) == Self.male.positions)
        let heavy = Self.male.positions(for: BodyShape(build: 1, belly: 0))
        let width = { (p: [SIMD3<Float>]) in p.map(\.x).max()! - p.map(\.x).min()! }
        let depth = { (p: [SIMD3<Float>]) in p.map(\.z).max()! - p.map(\.z).min()! }
        #expect(depth(heavy) > depth(Self.male.positions))
        #expect(width(heavy) >= width(Self.male.positions))
    }

    @Test("Shape to morph weights: reference 0, extremes 1, clamped")
    func weights() {
        #expect(Body3DMesh.weights(for: .reference) == [.lean: 0, .heavy: 0, .belly: 0])
        #expect(Body3DMesh.weights(for: BodyShape(build: 1, belly: 1)) == [.lean: 0, .heavy: 1, .belly: 1])
        #expect(Body3DMesh.weights(for: BodyShape(build: -0.5, belly: 0)) == [.lean: 1, .heavy: 0, .belly: 0])
        #expect(Body3DMesh.weights(for: BodyShape(build: 0.4, belly: 0.25)) == [.lean: 0, .heavy: 0.4, .belly: 0.25])
        #expect(Body3DMesh.weights(for: BodyShape(build: -3, belly: 7)) == [.lean: 1, .heavy: 0, .belly: 1])
    }

    @Test("Normals point out of a triangle and are unit length")
    func normals() {
        let n = Body3DMesh.normals(positions: [[0, 0, 0], [1, 0, 0], [0, 1, 0]], indices: [0, 1, 2])
        #expect(n.count == 3)
        for v in n { #expect(simd_distance(v, [0, 0, 1]) < 1e-5) }
        // The body's normals face away from its middle on the chest.
        let bn = Body3DMesh.normals(positions: Self.male.positions, indices: Self.male.indices)
        let chest = Self.male.muscles.indices.filter { Self.male.muscles[$0] == .chest && Self.male.strengths[$0] > 0.8 }
        #expect(!chest.isEmpty)
        let forward = chest.filter { bn[$0].z > 0 }.count
        #expect(Double(forward) > Double(chest.count) * 0.9)
    }

    @Test("Colours: outside a muscle is the body, the core of a full muscle is lime, helpers blue")
    func colours() {
        let body = Body3DShade.body
        #expect(Body3DShade.colour(level: 4, helper: false, strength: 0) == body)
        #expect(Body3DShade.colour(level: 0, helper: false, strength: 0) == body)
        #expect(simd_distance(Body3DShade.colour(level: 4, helper: false, strength: 1), Body3DShade.lime) < 1e-4)
        let blue = Body3DShade.colour(level: 0, helper: true, strength: 1)
        #expect(blue.z > blue.x && blue.z > blue.y)
        // A higher level is brighter at the core.
        let luma = { (c: SIMD4<Float>) in 0.3 * c.x + 0.59 * c.y + 0.11 * c.z }
        let cores = (1...4).map { luma(Body3DShade.colour(level: $0, helper: false, strength: 1)) }
        #expect(cores == cores.sorted() && Set(cores).count == 4)
        // The edge of a worked muscle is warmer (more red than green) than its core.
        let edge = Body3DShade.colour(level: 4, helper: false, strength: 0.16)
        #expect(edge.x > edge.y)
        // A worked level wins over being a helper.
        #expect(Body3DShade.colour(level: 3, helper: true, strength: 1) == Body3DShade.colour(level: 3, helper: false, strength: 1))
    }

    @Test("Vertex colours follow the levels")
    func vertexColours() {
        let mesh = Self.male
        let colours = mesh.colours(levels: [.quads: 4], helpers: [.abs])
        #expect(colours.count == mesh.positions.count)
        let quad = mesh.muscles.indices.filter { mesh.muscles[$0] == .quads }.max { mesh.strengths[$0] < mesh.strengths[$1] }!
        #expect(simd_distance(colours[quad], Body3DShade.lime) < 1e-4)
        let ab = mesh.muscles.indices.filter { mesh.muscles[$0] == .abs }.max { mesh.strengths[$0] < mesh.strengths[$1] }!
        #expect(colours[ab].z > colours[ab].x)
        let none = mesh.muscles.firstIndex { $0 == nil }!
        #expect(colours[none] == Body3DShade.body)
    }

    @Test("Where two muscles meet, their colours blend instead of switching")
    func edgesBlend() throws {
        let mesh = Self.male
        #expect(mesh.secondMuscles.count == mesh.positions.count && mesh.secondStrengths.count == mesh.positions.count)
        // The second muscle is never the first, and never stronger.
        #expect(mesh.positions.indices.allSatisfy { i in
            mesh.secondMuscles[i] == nil || (mesh.secondMuscles[i] != mesh.muscles[i] && mesh.secondStrengths[i] <= mesh.strengths[i])
        })
        let seam = try #require(mesh.positions.indices.first { i in
            mesh.muscles[i] == .upperBack && mesh.secondMuscles[i] == .obliques
                && mesh.secondStrengths[i] > 0.3 && mesh.strengths[i] - mesh.secondStrengths[i] < 0.1
        })
        let colours = mesh.colours(levels: [.upperBack: 4])
        let lime = Body3DShade.colour(level: 4, helper: false, strength: mesh.strengths[seam])
        let grey = Body3DShade.colour(level: 0, helper: false, strength: mesh.secondStrengths[seam])
        // Close to half way between the two, not one or the other.
        let mid = (lime + grey) / 2
        #expect(simd_distance(colours[seam], mid) < simd_distance(lime, grey) * 0.2)
        // Deep inside a muscle the colour is that muscle's.
        let core = try #require(mesh.positions.indices.filter { mesh.muscles[$0] == .upperBack }
            .max { mesh.strengths[$0] - mesh.secondStrengths[$0] < mesh.strengths[$1] - mesh.secondStrengths[$1] })
        #expect(simd_distance(colours[core], Body3DShade.colour(level: 4, helper: false, strength: mesh.strengths[core])) < 0.02)
    }

    @Test("Tapping a triangle picks the muscle it sits most in")
    func picking() throws {
        let mesh = Self.male
        let t = try #require((0..<mesh.triangleCount).first { i in
            (0..<3).allSatisfy { k in
                let v = Int(mesh.indices[i * 3 + k]); return mesh.muscles[v] == .glutes && mesh.strengths[v] > 0.6
            }
        })
        #expect(mesh.muscle(atTriangle: t) == .glutes)
        let bare = try #require((0..<mesh.triangleCount).first { i in
            (0..<3).allSatisfy { mesh.muscles[Int(mesh.indices[i * 3 + $0])] == nil }
        })
        #expect(mesh.muscle(atTriangle: bare) == nil)
        #expect(mesh.muscle(atTriangle: -1) == nil)
        #expect(mesh.muscle(atTriangle: mesh.triangleCount) == nil)
    }

    @Test("Broken files are refused, not crashed on")
    func broken() throws {
        #expect(throws: Body3DMesh.LoadError.self) { try Body3DMesh(data: Data("nope".utf8)) }
        let url = try #require(bundle.url(forResource: "Body3D-male", withExtension: "bin"))
        let good = try Data(contentsOf: url)
        #expect(throws: Body3DMesh.LoadError.self) { try Body3DMesh(data: good.prefix(good.count / 2)) }
        #expect(throws: Body3DMesh.LoadError.self) { try Body3DMesh(data: good.prefix(40)) }
        var badMagic = good; badMagic[0] = 0x58
        #expect(throws: Body3DMesh.LoadError.self) { try Body3DMesh(data: badMagic) }
        // A bundle without the files says so.
        #expect(throws: Body3DMesh.LoadError.missing) { try Body3DMesh.bundled(.male, bundle: Bundle(for: NSObject.self)) }
    }

    @Test("It opens on the side that worked more")
    func opening() {
        #expect(Body3DMesh.opening(levels: [:]) == .front)
        #expect(Body3DMesh.opening(levels: [.chest: 4, .abs: 2]) == .front)
        #expect(Body3DMesh.opening(levels: [.glutes: 4, .hamstrings: 3, .quads: 2]) == .back)
        #expect(Body3DMesh.opening(levels: [.glutes: 2, .quads: 2]) == .front)
        // Every muscle is on exactly one side.
        #expect(Body3DMesh.frontMuscles.isDisjoint(with: Body3DMesh.backMuscles))
        #expect(Body3DMesh.frontMuscles.union(Body3DMesh.backMuscles) == Set(MuscleID.allCases))
    }
}
