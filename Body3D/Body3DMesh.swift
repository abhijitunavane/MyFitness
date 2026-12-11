import Foundation
import simd

/// The 3D body of the muscle map: one MakeHuman (CC0) mesh per sex, built in Blender by
/// tools/muscle-3d. Each vertex knows the muscle it sits in and how deep inside it (1 at the centre,
/// fading to 0 at the edge), and three shape deltas let the body follow `BodyShape`.
/// The file format is described in tools/muscle-3d/pack_body.py.
struct Body3DMesh {
    enum Morph: String, CaseIterable, Hashable { case lean, heavy, belly }

    enum LoadError: Error, Equatable {
        case missing, badHeader, truncated, unknownMuscle(String), badIndex, missingDelta(String)
    }

    /// Metres, Y up, +Z to the front.
    let positions: [SIMD3<Float>]
    let muscles: [MuscleID?]
    let strengths: [Float]
    /// The next strongest muscle at each vertex and its strength, so edges between muscles blend.
    let secondMuscles: [MuscleID?]
    let secondStrengths: [Float]
    let indices: [UInt16]
    let deltas: [Morph: [SIMD3<Float>]]

    var triangleCount: Int { indices.count / 3 }

    init(data: Data) throws {
        var r = Reader(data: data)
        guard try r.bytes(4) == Array("MMB1".utf8), try r.u32() == 2 else { throw LoadError.badHeader }
        let count = Int(try r.u32()), indexCount = Int(try r.u32())
        guard count > 0, count <= 65_536, indexCount % 3 == 0 else { throw LoadError.badHeader }
        var names: [MuscleID] = []
        for _ in 0..<Int(try r.u8()) {
            let name = try r.string()
            guard let id = MuscleID(rawValue: name) else { throw LoadError.unknownMuscle(name) }
            names.append(id)
        }
        let floats = try r.floats(count * 3)
        positions = (0..<count).map { SIMD3(floats[$0 * 3], floats[$0 * 3 + 1], floats[$0 * 3 + 2]) }
        muscles = try r.bytes(count).map { Int($0) < names.count ? names[Int($0)] : nil }
        strengths = try r.bytes(count).map { Float($0) / 255 }
        secondMuscles = try r.bytes(count).map { Int($0) < names.count ? names[Int($0)] : nil }
        secondStrengths = try r.bytes(count).map { Float($0) / 255 }
        indices = try r.u16s(indexCount)
        guard indices.allSatisfy({ Int($0) < count }) else { throw LoadError.badIndex }
        var deltas: [Morph: [SIMD3<Float>]] = [:]
        for _ in 0..<Int(try r.u8()) {
            let name = try r.string()
            let scale = try r.floats(1)[0]
            let q = try r.i16s(count * 3)
            guard let morph = Morph(rawValue: name) else { continue }
            deltas[morph] = (0..<count).map {
                SIMD3(Float(q[$0 * 3]), Float(q[$0 * 3 + 1]), Float(q[$0 * 3 + 2])) * scale
            }
        }
        for morph in Morph.allCases where deltas[morph] == nil { throw LoadError.missingDelta(morph.rawValue) }
        self.deltas = deltas
    }

    static func bundled(_ sex: BodySex, bundle: Bundle = .main) throws -> Body3DMesh {
        guard let url = bundle.url(forResource: "Body3D-\(sex.rawValue)", withExtension: "bin") else {
            throw LoadError.missing
        }
        return try Body3DMesh(data: Data(contentsOf: url, options: .mappedIfSafe))
    }

    /// The blend of each delta for a shape: the same numbers as the 2D warp. `build` −0.5 is fully
    /// lean and 1 fully heavy; `belly` 0…1 as is.
    static func weights(for shape: BodyShape) -> [Morph: Float] {
        let build = Float(min(1, max(-0.5, shape.build)))
        return [.lean: max(0, -build) / 0.5, .heavy: max(0, build), .belly: Float(min(1, max(0, shape.belly)))]
    }

    func positions(for shape: BodyShape) -> [SIMD3<Float>] {
        let w = Self.weights(for: shape).filter { $0.value != 0 }
        guard !w.isEmpty else { return positions }
        var out = positions
        for (morph, weight) in w {
            guard let d = deltas[morph] else { continue }
            for i in out.indices { out[i] += d[i] * weight }
        }
        return out
    }

    /// Smooth vertex normals, each face weighted by its area.
    static func normals(positions: [SIMD3<Float>], indices: [UInt16]) -> [SIMD3<Float>] {
        var n = [SIMD3<Float>](repeating: .zero, count: positions.count)
        var i = 0
        while i + 2 < indices.count {
            let a = Int(indices[i]), b = Int(indices[i + 1]), c = Int(indices[i + 2])
            let f = simd_cross(positions[b] - positions[a], positions[c] - positions[a])
            n[a] += f; n[b] += f; n[c] += f
            i += 3
        }
        return n.map { simd_length($0) > 0 ? simd_normalize($0) : SIMD3(0, 0, 1) }
    }

    func colours(levels: [MuscleID: Int], helpers: Set<MuscleID> = [], highlighted: MuscleID? = nil) -> [SIMD4<Float>] {
        func shade(_ m: MuscleID, _ s: Float) -> SIMD4<Float> {
            let c = Body3DShade.colour(level: levels[m] ?? 0, helper: helpers.contains(m), strength: s)
            return m == highlighted ? Body3DShade.lifted(c, strength: s) : c
        }
        return muscles.indices.map { i in
            guard let m = muscles[i] else { return Body3DShade.body }
            let s1 = strengths[i], c1 = shade(m, s1)
            guard let m2 = secondMuscles[i], secondStrengths[i] > 0 else { return c1 }
            // Weighted by strength: half and half where the two meet, the first muscle's deeper in.
            let s2 = secondStrengths[i]
            return (c1 * s1 + shade(m2, s2) * s2) / (s1 + s2)
        }
    }

    static let frontMuscles: Set<MuscleID> = [.chest, .shoulders, .biceps, .forearms, .abs, .obliques, .quads, .adductors]
    static let backMuscles: Set<MuscleID> = [.triceps, .traps, .upperBack, .lowerBack, .glutes, .hamstrings, .calves]

    /// The side the 3D view opens on: the back only when the back muscles worked more; a tie is the front.
    static func opening(levels: [MuscleID: Int]) -> BodyArt.Facing {
        let sum = { (set: Set<MuscleID>) in set.reduce(0) { $0 + (levels[$1] ?? 0) } }
        return sum(backMuscles) > sum(frontMuscles) ? .back : .front
    }

    /// The muscle a tapped triangle sits most in, or nil for bare body.
    func muscle(atTriangle t: Int) -> MuscleID? {
        guard t >= 0, t < triangleCount else { return nil }
        var score: [MuscleID: Float] = [:]
        for k in 0..<3 {
            let v = Int(indices[t * 3 + k])
            if let m = muscles[v] { score[m, default: 0] += strengths[v] }
        }
        return score.filter { $0.value > 0 }.max { $0.value < $1.value }?.key
    }
}

/// The colours of the 3D body, in sRGB 0…1: graphite body; a worked muscle runs from a warm edge to
/// the 2D map's lime step for its level at the core; a helper is blue. Matches the approved 3D look.
enum Body3DShade {
    static let body = rgb(0x3C, 0x40, 0x48)
    static let lime = rgb(0xC6, 0xF4, 0x32)
    static let warm = rgb(0xC0, 0x7A, 0x2E)
    static let blue = rgb(0x5B, 0x9B, 0xFF)
    static let untrained = rgb(0x4A, 0x4C, 0x54)
    private static let steps: [Float] = [0, 0.32, 0.55, 0.78, 1]

    static func rgb(_ r: Int, _ g: Int, _ b: Int) -> SIMD4<Float> { SIMD4(Float(r) / 255, Float(g) / 255, Float(b) / 255, 1) }

    private static func mix(_ a: SIMD4<Float>, _ b: SIMD4<Float>, _ t: Float) -> SIMD4<Float> {
        a + (b - a) * min(1, max(0, t))
    }

    static func colour(level: Int, helper: Bool, strength s: Float) -> SIMD4<Float> {
        // 0 outside the muscle, 1 from 0.42 in, as the Blender ramp.
        let k = min(1, max(0, (s - 0.03) / 0.39))
        guard k > 0 else { return body }
        if level <= 0 {
            return mix(body, helper ? mix(body, blue, 0.85) : untrained, k)
        }
        let step = steps[min(4, level)]
        let core = mix(body, lime, step)
        let edge = mix(body, warm, 0.35 + 0.4 * step)
        return k < 0.33 ? mix(body, edge, k / 0.33) : mix(edge, core, (k - 0.33) / 0.67)
    }

    /// The tapped muscle, lifted towards white.
    static func lifted(_ c: SIMD4<Float>, strength s: Float) -> SIMD4<Float> {
        s > 0.03 ? mix(c, SIMD4(1, 1, 1, 1), 0.35) : c
    }
}

private struct Reader {
    let data: Data
    var at: Int

    init(data: Data) { self.data = data; at = data.startIndex }

    mutating func bytes(_ n: Int) throws -> [UInt8] {
        guard n >= 0, at + n <= data.endIndex else { throw Body3DMesh.LoadError.truncated }
        defer { at += n }
        return [UInt8](data[at..<at + n])
    }

    mutating func u8() throws -> UInt8 { try bytes(1)[0] }

    mutating func u32() throws -> UInt32 {
        let b = try bytes(4)
        return UInt32(b[0]) | UInt32(b[1]) << 8 | UInt32(b[2]) << 16 | UInt32(b[3]) << 24
    }

    mutating func string() throws -> String {
        guard let s = String(bytes: try bytes(Int(try u8())), encoding: .utf8) else { throw Body3DMesh.LoadError.badHeader }
        return s
    }

    private mutating func raw<T>(_ n: Int, as: T.Type) throws -> [T] {
        let size = n * MemoryLayout<T>.size
        guard at + size <= data.endIndex else { throw Body3DMesh.LoadError.truncated }
        defer { at += size }
        return data[at..<at + size].withUnsafeBytes { buf in
            (0..<n).map { buf.loadUnaligned(fromByteOffset: $0 * MemoryLayout<T>.size, as: T.self) }
        }
    }

    // The file is little endian, as every iPhone and Mac.
    mutating func floats(_ n: Int) throws -> [Float] { try raw(n, as: Float.self) }
    mutating func u16s(_ n: Int) throws -> [UInt16] { try raw(n, as: UInt16.self) }
    mutating func i16s(_ n: Int) throws -> [Int16] { try raw(n, as: Int16.self) }
}
