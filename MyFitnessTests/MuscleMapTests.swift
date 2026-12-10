import Foundation
import Testing

/// Locates this test bundle (Shared/ resources are copied into it).
private final class MuscleToken {}
private let bundle = Bundle(for: MuscleToken.self)

private func table() throws -> MuscleTable {
    try #require(MuscleTable.bundled(bundle: bundle), "missing ExerciseMuscles.json")
}

/// Every exercise name of every built-in video.
private let builtInNames: [String] = WorkoutTimeline.bundledIDs.flatMap { id in
    (WorkoutTimeline.bundled(id, bundle: bundle)?.blocks ?? []).flatMap(\.exercises)
}

@Suite("Muscle table")
struct MuscleTableTests {
    @Test func everyBuiltInVideoIsLoaded() {
        #expect(Set(builtInNames).count == 92)
    }

    /// Adding a built-in video without tagging its exercises fails here.
    @Test(arguments: Set(builtInNames).sorted())
    func everyBuiltInExerciseResolvesFromTheTable(_ name: String) throws {
        let r = MuscleResolver(table: try table()).resolve(name)
        #expect(r.source == .table, "\(name) came from \(r.source)")
        #expect(r.muscles != nil)
    }

    @Test func everyWeightIsOneHalfOrAQuarter() throws {
        for (key, entry) in try table().entries {
            for load in entry.muscles {
                #expect([1, 0.5, 0.25].contains(load.weight), "\(key): \(load.weight)")
            }
        }
    }

    @Test func breathingHasNoMuscles() throws {
        let r = MuscleResolver(table: try table()).resolve("Inhale Exhale")
        #expect(r.muscles?.kind == MuscleKind.none)
        #expect(r.muscles?.muscles.isEmpty == true)
    }

    @Test func badSameAsIsRejected() {
        let json = #"{"A": {"sameAs": "Missing"}}"#
        #expect(throws: MuscleTable.LoadError.self) { try MuscleTable(data: Data(json.utf8)) }
    }

    @Test func entryWithBothMusclesAndSameAsIsRejected() {
        let json = #"{"B": {"kind": "work", "muscles": []}, "A": {"sameAs": "B", "kind": "work", "muscles": []}}"#
        #expect(throws: MuscleTable.LoadError.self) { try MuscleTable(data: Data(json.utf8)) }
    }

    @Test func unknownMuscleIDIsRejected() {
        let json = #"{"A": {"kind": "work", "muscles": [{"id": "neck", "w": 1}]}}"#
        #expect(throws: (any Error).self) { try MuscleTable(data: Data(json.utf8)) }
    }

    @Test func sameAsCopiesTheEntry() throws {
        let t = try table()
        #expect(t.entry(for: "deadstop chest press") == t.entry(for: "chest press"))
    }
}

@Suite("Muscle names")
struct MuscleNameTests {
    @Test func sideSuffixIsStripped() {
        #expect(MuscleResolver.normalise("Split Squats R") == "split squat")
        #expect(MuscleResolver.normalise("Split Squat L") == "split squat")
        #expect(MuscleResolver.normalise("Lunge (right)") == "lunge")
        #expect(MuscleResolver.normalise("Lunge - L") == "lunge")
        #expect(MuscleResolver.normalise("Lunge left") == "lunge")
    }

    @Test func sideIsRead() {
        #expect(MuscleResolver.side(of: "Split Squats R") == .right)
        #expect(MuscleResolver.side(of: "Static Lunge L") == .left)
        #expect(MuscleResolver.side(of: "Lunge (left)") == .left)
        #expect(MuscleResolver.side(of: "Squats") == nil)
        #expect(MuscleResolver.side(of: "Chest Press") == nil)
    }

    @Test func ampersandAndPlusAreTheSame() {
        #expect(MuscleResolver.normalise("Reach Up & Down") == MuscleResolver.normalise("Reach Up + Down"))
    }

    @Test func pluralsFold() {
        #expect(MuscleResolver.normalise("Crunches") == MuscleResolver.normalise("Crunch"))
        #expect(MuscleResolver.normalise("Sumo Pulses") == MuscleResolver.normalise("Sumo Pulse"))
        #expect(MuscleResolver.normalise("Shoulder Press") == "shoulder press")
    }

    @Test func spacesAndCaseDontMatter() {
        #expect(MuscleResolver.normalise("  Push   UPS ") == MuscleResolver.normalise("Push Up"))
    }
}

@Suite("Muscle resolver")
struct MuscleResolverTests {
    private func entry(_ kind: MuscleKind, _ loads: [(MuscleID, Double)]) -> ExerciseMuscles {
        ExerciseMuscles(kind: kind, muscles: loads.map { MuscleLoad(id: $0.0, weight: $0.1) })
    }

    @Test func overrideBeatsTheTable() throws {
        let mine = entry(.work, [(.calves, 1)])
        let r = MuscleResolver(table: try table(), overrides: ["squat": mine]).resolve("Squats")
        #expect(r.source == .override)
        #expect(r.muscles == mine)
    }

    @Test func ownEntryWinsBeforeTheCompoundSplit() throws {
        let r = MuscleResolver(table: try table()).resolve("4 Crunches + 4 Squat Pulses")
        #expect(r.source == .table)
        #expect(r.muscles?.weight(of: .abs) == 1)
    }

    @Test func compoundTakesTheHigherWeightNotTheSum() throws {
        let t = MuscleTable(entries: [
            "squat": entry(.work, [(.quads, 1), (.glutes, 0.5)]),
            "curl": entry(.work, [(.biceps, 1), (.glutes, 0.25)]),
        ])
        let r = MuscleResolver(table: t).resolve("Squat + Curl")
        #expect(r.source == .compound)
        #expect(r.muscles?.weight(of: .quads) == 1)
        #expect(r.muscles?.weight(of: .biceps) == 1)
        #expect(r.muscles?.weight(of: .glutes) == 0.5)
    }

    @Test func compoundKindIsTheStrongest() {
        let t = MuscleTable(entries: [
            "jack": entry(.cardio, [(.calves, 0.5)]),
            "fold": entry(.stretch, [(.hamstrings, 1)]),
            "row": entry(.work, [(.upperBack, 1)]),
        ])
        let resolver = MuscleResolver(table: t)
        #expect(resolver.resolve("Jack + Fold").muscles?.kind == .cardio)
        #expect(resolver.resolve("Fold + Row").muscles?.kind == .work)
    }

    @Test func compoundWithAnUnknownPartIsUnknown() {
        let t = MuscleTable(entries: ["squat": entry(.work, [(.quads, 1)])])
        #expect(MuscleResolver(table: t).resolve("Squat + Moonwalk").source == .unknown)
    }

    @Test func tempoWordsAreDroppedOnlyWhenThatFindsAnEntry() {
        let t = MuscleTable(entries: ["goblet squat": entry(.work, [(.quads, 1)])])
        let r = MuscleResolver(table: t).resolve("Slow Goblet Squats")
        #expect(r.source == .table)
        #expect(r.muscles?.weight(of: .quads) == 1)
    }

    @Test func unknownNameIsUnknown() throws {
        let r = MuscleResolver(table: try table()).resolve("Moonwalk")
        #expect(r.source == .unknown)
        #expect(r.muscles == nil)
    }

    /// A sided muscle gets half credit on a one-sided exercise; R + L make one set.
    @Test func sidedCredit() throws {
        let resolver = MuscleResolver(table: try table())
        let right = resolver.resolve("Split Squat R")
        #expect(right.credit(for: .quads) == 0.5)
        let push = resolver.resolve("Leg Lift + Push Up R")
        #expect(push.credit(for: .chest) == 1)
        #expect(push.credit(for: .glutes) == 0.125)
        #expect(resolver.resolve("Squats").credit(for: .quads) == 1)
        // A name with no side gets full credit even for a sided muscle.
        #expect(resolver.resolve("Split Squat").credit(for: .quads) == 1)
    }

    /// A stretch part of a work move doesn't make its muscles work.
    @Test func stretchPartOfAWorkMoveIsLeftOut() {
        let t = MuscleTable(entries: [
            "squat": entry(.work, [(.quads, 1)]),
            "hamstring stretch": entry(.stretch, [(.hamstrings, 1)]),
        ])
        let r = MuscleResolver(table: t).resolve("Squat + Hamstring Stretch")
        #expect(r.muscles?.kind == .work)
        #expect(r.muscles?.weight(of: .hamstrings) == 0)
        #expect(r.muscles?.weight(of: .quads) == 1)
    }

    @Test func compoundWithoutSpacesSplits() {
        let t = MuscleTable(entries: ["squat": entry(.work, [(.quads, 1)]), "curl": entry(.work, [(.biceps, 1)])])
        #expect(MuscleResolver(table: t).resolve("Squat+Curl").source == .compound)
    }

    /// Two equal weights: the bilateral one wins, whatever the order.
    @Test func tiesPreferBothSides() {
        let one = ExerciseMuscles(kind: .work, muscles: [MuscleLoad(id: .quads, weight: 1, sided: true)])
        let both = ExerciseMuscles(kind: .work, muscles: [MuscleLoad(id: .quads, weight: 1)])
        #expect(MuscleResolver.combine([one, both]).muscles.first?.sided == false)
        #expect(MuscleResolver.combine([both, one]).muscles.first?.sided == false)
    }

    @Test func overridesAreFoundByAnyFormOfTheName() throws {
        let mine = entry(.work, [(.calves, 1)])
        let r = MuscleResolver(table: try table(), overrides: ["Split Squats R": mine])
        #expect(r.resolve("Split Squat L").source == .override)
    }
}

@Suite("Muscle names, more forms")
struct MuscleNameFormTests {
    @Test func pressesFold() {
        #expect(MuscleResolver.normalise("Shoulder Presses") == "shoulder press")
        #expect(MuscleResolver.normalise("Push Presses") == "push press")
    }

    @Test func moreSideForms() {
        #expect(MuscleResolver.side(of: "Lunge-R") == .right)
        #expect(MuscleResolver.side(of: "Lunge (Right side)") == .right)
        #expect(MuscleResolver.normalise("Lunge-R") == "lunge")
        #expect(MuscleResolver.normalise("Lunge (Left side)") == "lunge")
        #expect(MuscleResolver.side(of: "Step-Up") == nil)
    }

    @Test func duplicateNamesAreRejected() {
        let json = #"{"Split Squat":{"kind":"work","muscles":[{"id":"quads","w":1}]},"Split Squats":{"kind":"work","muscles":[{"id":"glutes","w":1}]}}"#
        #expect(throws: MuscleTable.LoadError.self) { try MuscleTable(data: Data(json.utf8)) }
    }
}
