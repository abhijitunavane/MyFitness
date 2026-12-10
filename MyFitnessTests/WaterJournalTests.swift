import Foundation
import Testing

/// Today's drinks and Undos sent from one device, re-sent as one batch when the other app comes
/// to the front, so its numbers are live even when the single message was missed.
@Suite("Water journal")
struct WaterJournalTests {
    static let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/London")!
        return c
    }()
    static func at(_ hour: Int, _ minute: Int = 0, day: Int = 10) -> Date {
        cal.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }
    static let a = UUID(), b = UUID()

    @Test func keepsTodaysDrinksAndUndosInOrder() {
        var journal = WaterJournal()
        journal.record(WaterLogged(ml: 250, date: Self.at(9), id: Self.a), now: Self.at(9), calendar: Self.cal)
        journal.record(WaterLogged(ml: 500, date: Self.at(10), id: Self.b), now: Self.at(10), calendar: Self.cal)
        journal.record(WaterLogged(ml: -500, date: Self.at(10), id: Self.b), now: Self.at(10, 1), calendar: Self.cal)
        #expect(journal.today(now: Self.at(11), calendar: Self.cal) == [
            WaterLogged(ml: 250, date: Self.at(9), id: Self.a),
            WaterLogged(ml: 500, date: Self.at(10), id: Self.b),
            WaterLogged(ml: -500, date: Self.at(10), id: Self.b),
        ])
    }

    @Test func forgetsOtherDaysAndDrinksWithoutAnID() {
        var journal = WaterJournal()
        journal.record(WaterLogged(ml: 250, date: Self.at(22, day: 9), id: Self.a), now: Self.at(22, day: 9), calendar: Self.cal)
        journal.record(WaterLogged(ml: 300, date: Self.at(8), id: nil), now: Self.at(8), calendar: Self.cal)
        journal.record(WaterLogged(ml: 500, date: Self.at(9), id: Self.b), now: Self.at(9), calendar: Self.cal)
        #expect(journal.today(now: Self.at(9), calendar: Self.cal) == [WaterLogged(ml: 500, date: Self.at(9), id: Self.b)])
    }

    @Test func ignoresTheSameDrinkTwice() {
        var journal = WaterJournal()
        let drink = WaterLogged(ml: 250, date: Self.at(9), id: Self.a)
        journal.record(drink, now: Self.at(9), calendar: Self.cal)
        journal.record(drink, now: Self.at(9), calendar: Self.cal)
        #expect(journal.today(now: Self.at(9), calendar: Self.cal) == [drink])
    }

    @Test func survivesBeingSaved() throws {
        var journal = WaterJournal()
        journal.record(WaterLogged(ml: 250, date: Self.at(9), id: Self.a), now: Self.at(9), calendar: Self.cal)
        let copy = try JSONDecoder().decode(WaterJournal.self, from: JSONEncoder().encode(journal))
        #expect(copy == journal)
    }

    @Test func theBatchMessageRoundTrips() {
        let drinks = [WaterLogged(ml: 250, date: Self.at(9), id: Self.a), WaterLogged(ml: -250, date: Self.at(9), id: Self.a)]
        #expect(WaterJournal.batch(from: WaterJournal.batchMessage(drinks)) == drinks)
        #expect(WaterJournal.batch(from: WaterJournal.batchMessage([])) == [])
        #expect(WaterJournal.batch(from: ["waterLoggedMl": 250]) == nil)
    }

    @Test func theRequestIsRecognised() {
        #expect(WaterJournal.isRequest(WaterJournal.request))
        #expect(!WaterJournal.isRequest(WaterJournal.batchMessage([])))
        #expect(WaterLogged(message: WaterJournal.request) == nil)
    }

    /// The other device takes in the whole batch more than once without counting a drink twice.
    /// Health here has synced the drink and forgotten it as pending; the next batch must not
    /// bring it back as a new drink.
    @Test func aBatchAfterHealthSyncedDoesNotCountAgain() {
        let drink = WaterLogged(ml: 500, date: Self.at(9), id: Self.a)
        var pending = WaterPending()
        let first = pending.receive(drink, now: Self.at(9), calendar: Self.cal)
        #expect(first)
        pending.prune(present: [Self.a], now: Self.at(10), calendar: Self.cal)
        let again = pending.receive(drink, now: Self.at(15), calendar: Self.cal)
        #expect(!again)
        #expect(pending.adjustment(present: [Self.a], now: Self.at(15), calendar: Self.cal) == 0)
        // An Undo of it still takes it off.
        let undo = pending.receive(WaterLogged(ml: -500, date: Self.at(9), id: Self.a), now: Self.at(15), calendar: Self.cal)
        #expect(undo)
        #expect(pending.adjustment(present: [Self.a], now: Self.at(15), calendar: Self.cal) == -500)
    }

    /// The tracker says whether a drink was new, so a re-sent one doesn't cancel a snoozed
    /// reminder or count again.
    @MainActor @Test func theTrackerTakesEachDrinkOnce() {
        let tracker = WaterTracker(defaults: nil)
        let drink = WaterLogged(ml: 500, date: Self.at(9), id: Self.a)
        let first = tracker.receive(drink, now: Self.at(9), calendar: Self.cal)
        let again = tracker.receive(drink, now: Self.at(9, 5), calendar: Self.cal)
        #expect(first && !again)
        #expect(tracker.todayMl == 500)
    }

    /// A pending list saved by the previous version (no record of drinks seen) still loads.
    @Test func anOlderSavedPendingListStillLoads() throws {
        var pending = WaterPending()
        pending.receive(WaterLogged(ml: 500, date: Self.at(9), id: Self.a), now: Self.at(9), calendar: Self.cal)
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(pending)) as! [String: Any]
        json.removeValue(forKey: "seen")
        let old = try JSONDecoder().decode(WaterPending.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(old.adjustment(present: [], now: Self.at(10), calendar: Self.cal) == 500)
    }

    @Test func aRepeatedBatchCountsEachDrinkOnce() {
        let drinks = [WaterLogged(ml: 250, date: Self.at(9), id: Self.a), WaterLogged(ml: 500, date: Self.at(10), id: Self.b),
                      WaterLogged(ml: -500, date: Self.at(10), id: Self.b)]
        var pending = WaterPending()
        for _ in 0..<2 { drinks.forEach { pending.receive($0, now: Self.at(11), calendar: Self.cal) } }
        #expect(pending.adjustment(present: [], now: Self.at(11), calendar: Self.cal) == 250)
    }
}
