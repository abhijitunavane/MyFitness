import CoreGraphics
import Testing

/// Swiping the water Undo toast away, like a notification: down or sideways.
@Suite("Toast swipe")
struct ToastSwipeTests {
    @Test func aShortDragSpringsBack() {
        #expect(!ToastSwipe.dismisses(translation: CGSize(width: 10, height: 15), predictedEnd: CGSize(width: 12, height: 20)))
    }

    @Test func draggingDownOrSidewaysFarEnoughDismisses() {
        #expect(ToastSwipe.dismisses(translation: CGSize(width: 0, height: 50), predictedEnd: CGSize(width: 0, height: 50)))
        #expect(ToastSwipe.dismisses(translation: CGSize(width: -110, height: 0), predictedEnd: CGSize(width: -110, height: 0)))
        #expect(ToastSwipe.dismisses(translation: CGSize(width: 110, height: 5), predictedEnd: CGSize(width: 110, height: 5)))
    }

    @Test func aQuickFlickDismisses() {
        #expect(ToastSwipe.dismisses(translation: CGSize(width: 0, height: 20), predictedEnd: CGSize(width: 0, height: 140)))
    }

    @Test func draggingUpNeverDismisses() {
        #expect(!ToastSwipe.dismisses(translation: CGSize(width: 0, height: -200), predictedEnd: CGSize(width: 0, height: -400)))
    }

    @Test func theToastFollowsTheFingerButResistsUpward() {
        #expect(ToastSwipe.offset(for: CGSize(width: 30, height: 40)) == CGSize(width: 30, height: 40))
        let up = ToastSwipe.offset(for: CGSize(width: 0, height: -100))
        #expect(up.height < 0 && up.height > -20)
    }
}
