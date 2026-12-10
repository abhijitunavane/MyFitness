import Foundation

/// The 15 muscle groups the map shows. The raw values name the regions of the 2D art and the 3D body.
enum MuscleID: String, CaseIterable, Codable, Hashable, Identifiable {
    case chest, shoulders, biceps, triceps, forearms, abs, obliques, traps, upperBack, lowerBack
    case glutes, quads, hamstrings, adductors, calves

    var id: String { rawValue }

    var title: String {
        switch self {
        case .chest: "Chest"
        case .shoulders: "Shoulders"
        case .biceps: "Biceps"
        case .triceps: "Triceps"
        case .forearms: "Forearms"
        case .abs: "Abs"
        case .obliques: "Obliques"
        case .traps: "Traps"
        case .upperBack: "Upper back"
        case .lowerBack: "Lower back"
        case .glutes: "Glutes"
        case .quads: "Quads"
        case .hamstrings: "Hamstrings"
        case .adductors: "Inner thighs"
        case .calves: "Calves"
        }
    }
}

/// How an exercise counts: `work` and `cardio` are volume (cardio at half), `stretch` only outlines,
/// `none` (breathing, transitions) is ignored.
enum MuscleKind: String, Codable, Hashable {
    case work, cardio, stretch, none

    /// Strongest first when two moves are combined into one.
    fileprivate var rank: Int {
        switch self {
        case .work: 3
        case .cardio: 2
        case .stretch: 1
        case .none: 0
        }
    }
}

/// One muscle of an exercise. `weight`: 1 primary, 0.5 secondary, 0.25 helper. `sided`: worked by
/// the named side only, so a one-sided exercise gives it half credit.
struct MuscleLoad: Codable, Hashable {
    var id: MuscleID
    var weight: Double
    var sided: Bool

    init(id: MuscleID, weight: Double, sided: Bool = false) {
        self.id = id
        self.weight = weight
        self.sided = sided
    }

    private enum CodingKeys: String, CodingKey { case id, w, sided }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(MuscleID.self, forKey: .id)
        weight = try c.decode(Double.self, forKey: .w)
        sided = try c.decodeIfPresent(Bool.self, forKey: .sided) ?? false
    }

    func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(weight, forKey: .w)
        if sided { try c.encode(true, forKey: .sided) }
    }
}

/// What one exercise works.
struct ExerciseMuscles: Codable, Hashable {
    var kind: MuscleKind
    var muscles: [MuscleLoad]

    func weight(of id: MuscleID) -> Double { muscles.first { $0.id == id }?.weight ?? 0 }
}

/// The bundled exercise → muscles table, keyed by normalised name.
struct MuscleTable {
    enum LoadError: Error, Equatable {
        case badSameAs(String)
        case bothMusclesAndSameAs(String)
        case noMuscles(String)
        /// Two names that normalise to the same key ("Split Squat" and "Split Squats").
        case duplicate(String)
    }

    let entries: [String: ExerciseMuscles]

    /// Names that normalise to the same key: the first in sorted order wins.
    init(entries: [String: ExerciseMuscles]) {
        self.entries = Dictionary(entries.sorted { $0.key < $1.key }.map { (MuscleResolver.normalise($0.key), $0.value) }) { a, _ in a }
    }

    /// JSON: `{ "Name": { "kind": "work", "muscles": [{ "id": "quads", "w": 1, "sided": true }] } }`, or
    /// `{ "Name": { "sameAs": "Other name" } }`.
    init(data: Data) throws {
        struct Raw: Decodable {
            var kind: MuscleKind?
            var muscles: [MuscleLoad]?
            var sameAs: String?
        }
        let raw = try JSONDecoder().decode([String: Raw].self, from: data)
        var seen: Set<String> = []
        for name in raw.keys.sorted() where !seen.insert(MuscleResolver.normalise(name)).inserted {
            throw LoadError.duplicate(name)
        }
        var own: [String: ExerciseMuscles] = [:]
        for (name, r) in raw where r.sameAs == nil {
            guard let kind = r.kind, let muscles = r.muscles else { throw LoadError.noMuscles(name) }
            own[MuscleResolver.normalise(name)] = ExerciseMuscles(kind: kind, muscles: muscles)
        }
        var all = own
        for (name, r) in raw {
            guard let target = r.sameAs else { continue }
            guard r.kind == nil, r.muscles == nil else { throw LoadError.bothMusclesAndSameAs(name) }
            guard let e = own[MuscleResolver.normalise(target)] else { throw LoadError.badSameAs(name) }
            all[MuscleResolver.normalise(name)] = e
        }
        entries = all
    }

    static func bundled(bundle: Bundle = .main) -> MuscleTable? {
        guard let url = bundle.url(forResource: "ExerciseMuscles", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? MuscleTable(data: data)
    }

    func entry(for name: String) -> ExerciseMuscles? { entries[MuscleResolver.normalise(name)] }
}

/// Finds the muscles of an exercise by name: the user's own tags, then the table, then the table with
/// tempo words dropped, then "A + B" from its parts.
struct MuscleResolver {
    enum Source: Equatable { case override, table, compound, unknown }
    enum Side: Equatable { case left, right }

    struct Resolution: Equatable {
        var muscles: ExerciseMuscles?
        var source: Source
        var side: Side?

        /// The share of a set this exercise gives a muscle: its weight, halved for a sided muscle on a
        /// one-sided exercise (R + L make one set).
        func credit(for id: MuscleID) -> Double {
            guard let load = muscles?.muscles.first(where: { $0.id == id }) else { return 0 }
            return load.weight * (side != nil && load.sided ? 0.5 : 1)
        }
    }

    let table: MuscleTable
    /// The user's own tags, keyed by normalised name.
    let overrides: [String: ExerciseMuscles]

    init(table: MuscleTable, overrides: [String: ExerciseMuscles] = [:]) {
        self.table = table
        self.overrides = MuscleTable(entries: overrides).entries
    }

    func resolve(_ name: String) -> Resolution {
        let side = Self.side(of: name)
        let key = Self.normalise(name)
        if let o = overrides[key] { return Resolution(muscles: o, source: .override, side: side) }
        if let e = lookup(key) { return Resolution(muscles: e, source: .table, side: side) }
        let parts = key.components(separatedBy: "+").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        if parts.count > 1 {
            let found = parts.map { overrides[$0] ?? lookup($0) }
            if found.allSatisfy({ $0 != nil }) {
                return Resolution(muscles: Self.combine(found.compactMap { $0 }), source: .compound, side: side)
            }
        }
        return Resolution(muscles: nil, source: .unknown, side: side)
    }

    private func lookup(_ key: String) -> ExerciseMuscles? {
        if let e = table.entries[key] { return e }
        let plain = Self.dropTempo(key)
        return plain == key ? nil : table.entries[plain]
    }

    /// The strongest kind, with muscles from the parts that count for it (a stretch inside a work move
    /// adds nothing); the higher weight per muscle, not the sum; on a tie, both sides.
    static func combine(_ parts: [ExerciseMuscles]) -> ExerciseMuscles {
        let kind = parts.map(\.kind).max { $0.rank < $1.rank } ?? .none
        let counting = kind == .work || kind == .cardio ? parts.filter { $0.kind == .work || $0.kind == .cardio } : parts
        var best: [MuscleID: MuscleLoad] = [:]
        for p in counting {
            for m in p.muscles {
                guard let old = best[m.id] else { best[m.id] = m; continue }
                if m.weight > old.weight || (m.weight == old.weight && old.sided && !m.sided) { best[m.id] = m }
            }
        }
        return ExerciseMuscles(kind: kind, muscles: MuscleID.allCases.compactMap { best[$0] })
    }

    // MARK: names

    private static let sidePattern = try! NSRegularExpression(
        pattern: #"(?:\s+-?\s*|\s*-\s*)\(?(r|l|right|left)(?:\s+side)?\)?$"#, options: [.caseInsensitive])

    static func side(of name: String) -> Side? {
        let s = name.trimmingCharacters(in: .whitespaces)
        guard let m = sidePattern.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)),
              let r = Range(m.range(at: 1), in: s) else { return nil }
        return s[r].lowercased().hasPrefix("r") ? .right : .left
    }

    /// Lower-case, `&` → `+`, side dropped, spaces collapsed, plurals folded.
    static func normalise(_ name: String) -> String {
        var s = name.trimmingCharacters(in: .whitespaces)
        if let m = sidePattern.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)), let r = Range(m.range, in: s) {
            s.removeSubrange(r)
        }
        s = s.lowercased().replacingOccurrences(of: "&", with: "+").replacingOccurrences(of: "+", with: " + ")
        let words = s.split(whereSeparator: { $0.isWhitespace }).map { fold(String($0)) }
        return words.joined(separator: " ")
    }

    private static func fold(_ w: String) -> String {
        guard w.count > 2, w.last == "s", w.allSatisfy(\.isLetter) else { return w }
        if w.hasSuffix("ss") || w.hasSuffix("us") || w.hasSuffix("is") { return w }
        if ["ches", "shes", "xes", "sses", "zzes"].contains(where: w.hasSuffix) { return String(w.dropLast(2)) }
        return String(w.dropLast())
    }

    private static let tempo = try! NSRegularExpression(
        pattern: #"\b(?:\d+ sec hold|\d+ x|1/2 rep|pause at bottom|slow|alternating|deadstop|pulse|\d+)\b"#)

    /// Counts and tempo words ("slow", "3 sec hold", "2 x") dropped, for a second try.
    static func dropTempo(_ key: String) -> String {
        let s = tempo.stringByReplacingMatches(in: key, range: NSRange(key.startIndex..., in: key), withTemplate: "")
        return s.split(separator: " ").joined(separator: " ")
            .replacingOccurrences(of: "+ +", with: "+")
            .trimmingCharacters(in: CharacterSet(charactersIn: " +"))
    }
}
