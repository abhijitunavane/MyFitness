/// Turns Digital Crown rotation into discrete "go back" gestures.
/// Fires once each time the crown has been turned back `threshold` units from the
/// furthest-forward point since the last trigger; turning forward never fires.
struct CrownBackDetector {
    let threshold: Double
    private var anchor: Double = 0

    init(threshold: Double) { self.threshold = threshold }

    /// Feed the crown's current accumulated value. Returns true when a "back" should happen.
    mutating func update(_ value: Double) -> Bool {
        if value > anchor { anchor = value }
        guard anchor - value >= threshold else { return false }
        anchor = value
        return true
    }
}
