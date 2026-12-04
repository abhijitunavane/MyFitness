import Testing

@Suite("Digital Crown: turn back to go back")
struct CrownBackDetectorTests {
    /// Feeds crown values in order and returns which ones triggered "back".
    private func triggers(_ values: [Double], threshold: Double = 3) -> [Bool] {
        var d = CrownBackDetector(threshold: threshold)
        return values.map { d.update($0) }
    }

    @Test func smallNudgeDoesNothing() {
        #expect(triggers([-1, -2]) == [false, false])
    }

    @Test func fullTurnBackTriggersOnce() {
        // -4 is still the same turn: it needs another full 3 back from -3.
        #expect(triggers([-2, -3, -4]) == [false, true, false])
    }

    @Test func keepTurningTriggersAgain() {
        #expect(triggers([-3, -6]) == [true, true])
    }

    @Test func turningForwardNeverTriggersAndResetsTheStart() {
        // 3 back from the furthest-forward point (10) is 7.
        #expect(triggers([5, 10, 8, 7]) == [false, false, false, true])
    }
}
