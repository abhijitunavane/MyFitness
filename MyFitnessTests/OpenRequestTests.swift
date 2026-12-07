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
