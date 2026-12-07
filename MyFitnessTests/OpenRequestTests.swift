import Foundation
import Testing

@Suite("Opening a video the watch asked for")
struct OpenRequestTests {
    @Test func waitsUntilTheAppIsInFront() {
        var q = PendingOpen()
        q.received("cbKkB3POqaY")                 // tapped the notification: the app is still coming forward
        #expect(q.take(appIsActive: false) == nil)
        #expect(q.take(appIsActive: true) == "cbKkB3POqaY")
        #expect(q.take(appIsActive: true) == nil)  // opened once
    }

    @Test func theLatestRequestWins() {
        var q = PendingOpen()
        q.received("cbKkB3POqaY")
        q.received("WxAkMuXERBE")
        #expect(q.take(appIsActive: true) == "WxAkMuXERBE")
    }

    @Test func nothingToOpen() {
        var q = PendingOpen()
        #expect(q.take(appIsActive: true) == nil)
    }
}

@Suite("The watch asking the phone to open a video")
struct OpenVideoDecisionTests {
    private let t0 = Date(timeIntervalSinceReferenceDate: 50_000)

    @Test func keepsWhenItWasSent() throws {
        let r = OpenVideoRequest(videoID: "WxAkMuXERBE", sentAt: t0)
        #expect(try #require(OpenVideoRequest(message: r.message)).sentAt == t0)
    }

    @Test func opensAFreshRequest() {
        let r = OpenVideoRequest(videoID: "WxAkMuXERBE", sentAt: t0)
        #expect(r.shouldOpen(now: t0.addingTimeInterval(5), workoutInProgress: false))
    }

    @Test func ignoresOneQueuedLongAgo() {
        // A queued transfer that arrives minutes later must not start a workout out of nowhere.
        let r = OpenVideoRequest(videoID: "WxAkMuXERBE", sentAt: t0)
        #expect(!r.shouldOpen(now: t0.addingTimeInterval(OpenVideoRequest.maxAge + 1), workoutInProgress: false))
    }

    @Test func ignoresTheVideoAlreadyShowing() {
        // A second tap, or a burst of queued taps, must not close and reopen the workout screen.
        let r = OpenVideoRequest(videoID: "WxAkMuXERBE", sentAt: t0)
        #expect(!r.shouldOpen(now: t0, workoutInProgress: false, showing: "WxAkMuXERBE"))
        #expect(r.shouldOpen(now: t0, workoutInProgress: false, showing: "cbKkB3POqaY"))
    }

    @Test func roundTripsToTheSameInstant() throws {
        let r = OpenVideoRequest(videoID: "WxAkMuXERBE", sentAt: Date())
        #expect(try #require(OpenVideoRequest(message: r.message)) == r)
    }

    @Test func neverInterruptsAWorkoutInProgress() {
        let r = OpenVideoRequest(videoID: "WxAkMuXERBE", sentAt: t0)
        #expect(!r.shouldOpen(now: t0, workoutInProgress: true))
    }
}

@Suite("Check iPhone on the watch")
struct PhoneAskTests {
    private let t0 = Date(timeIntervalSinceReferenceDate: 50_000)

    @Test func showsCheckIPhoneForAWhileThenStartAgain() {
        let ask = PhoneAsk(videoID: "a", at: t0)
        #expect(ask.isWaiting(for: "a", at: t0.addingTimeInterval(5)))
        #expect(!ask.isWaiting(for: "b", at: t0.addingTimeInterval(5)))
        #expect(!ask.isWaiting(for: "a", at: t0.addingTimeInterval(PhoneAsk.shownFor + 1)))
    }
}

/// The phone's workout sheet for the watch, Siri or a notification: every opening is a fresh
/// sheet (so it starts the player even for the same video), and one already up closes first.
@Suite("Workout sheet queue")
struct WorkoutSheetQueueTests {
    @Test func opensAtOnceWhenNothingIsShowing() {
        var q = WorkoutSheetQueue<String>()
        q.open("a")
        #expect(q.current?.item == "a")
    }

    @Test func theSameVideoAgainIsANewSheetNotTheOldOne() {
        // After a workout the old sheet (its player already started once) is still up: it must
        // close and a new one open, or the player never starts again.
        var q = WorkoutSheetQueue<String>()
        q.open("a")
        let first = q.current?.id
        q.open("a")
        #expect(q.current == nil)                  // closing the old one first
        q.dismissed()                              // SwiftUI says it has gone
        #expect(q.current?.item == "a")
        #expect(q.current?.id != first)
    }

    @Test func waitsForTheOldSheetToGoHoweverLongItTakes() {
        var q = WorkoutSheetQueue<String>()
        q.open("a")
        q.open("b")
        q.open("c")                                // asked again while the first is still closing
        #expect(q.current == nil)
        q.dismissed()
        #expect(q.current?.item == "c")            // only the latest, once
        q.dismissed()                              // a stray second report changes nothing
        #expect(q.current?.item == "c")
    }

    @Test func closingTheSheetByHandLeavesNothingWaiting() {
        var q = WorkoutSheetQueue<String>()
        q.open("a")
        q.closedByUser()
        q.dismissed()
        #expect(q.current == nil)
        q.open("b")
        #expect(q.current?.item == "b")
    }

    @Test func ifTheOldSheetNeverReportsGoingTheNewOneOpensAnyway() {
        var q = WorkoutSheetQueue<String>()
        q.open("a")
        q.open("b")
        q.stopWaiting(q.wait)
        #expect(q.current?.item == "b")
    }

    @Test func anOldFallbackDoesntCutShortALaterWait() {
        var q = WorkoutSheetQueue<String>()
        q.open("a")
        q.open("b")
        let first = q.wait
        q.dismissed()                              // b opens
        q.open("c")                                // a second wait while b closes
        q.stopWaiting(first)                       // the first wait's fallback fires late
        #expect(q.current == nil)                  // still waiting for b to go
        q.dismissed()
        #expect(q.current?.item == "c")
    }

    @Test func knowsWhichVideoIsUpOrOnItsWay() {
        var q = WorkoutSheetQueue<String>()
        #expect(q.upcoming == nil)
        q.open("a")
        #expect(q.upcoming == "a")
        q.open("b")
        #expect(q.upcoming == "b")
        q.dismissed()
        q.closedByUser()
        #expect(q.upcoming == nil)                 // closed by hand: asking again opens it
    }
}
