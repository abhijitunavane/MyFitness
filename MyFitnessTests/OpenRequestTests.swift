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
