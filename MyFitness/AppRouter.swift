import OSLog
import SwiftUI
import UIKit
import UserNotifications

private let log = Logger(subsystem: "com.abhicodes.myfitness", category: "watch-sync")

/// Opens a video workout the watch asked for: at once if the app is in front, otherwise through
/// a notification the user taps.
@MainActor
final class AppRouter: NSObject, ObservableObject {
    static let shared = AppRouter()

    /// The workout to show (and start) now.
    @Published var requested: WorkoutTimeline?
    /// A video asked for while the app wasn't in front yet (a notification tap); opened by
    /// `openPending()` once it is.
    private var pending = PendingOpen()

    private static let videoIDKey = "videoID"

    func activate() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.requestAuthorization(options: [.alert, .sound]) { _, error in
            if let error { log.error("Notification permission failed: \(error.localizedDescription, privacy: .public)") }
        }
    }

    func open(_ request: OpenVideoRequest) {
        guard let timeline = WorkoutTimeline.find(request.videoID) else { return }
        log.info("Opening \(request.videoID, privacy: .public), app state \(UIApplication.shared.applicationState.rawValue)")
        if UIApplication.shared.applicationState == .active {
            show(timeline)
            return
        }
        let content = UNMutableNotificationContent()
        content.title = timeline.title
        content.body = "Tap to start the video your watch asked for."
        content.sound = .default
        content.userInfo = [Self.videoIDKey: request.videoID]
        let note = UNNotificationRequest(identifier: "openVideo", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(note) { error in
            if let error { log.error("Couldn't post notification: \(error.localizedDescription, privacy: .public)") }
        }
    }

    /// Called when the app becomes active: opens a video asked for while it was coming forward.
    func openPending() {
        guard let id = pending.take(appIsActive: UIApplication.shared.applicationState == .active),
              let timeline = WorkoutTimeline.find(id) else { return }
        log.info("Opening \(id, privacy: .public) from the notification")
        show(timeline)
    }

    /// Shows the workout, replacing one already shown (setting the same sheet twice shows nothing).
    private func show(_ timeline: WorkoutTimeline) {
        guard requested != nil else { requested = timeline; return }
        requested = nil
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(400))      // let the old sheet close first
            self.requested = timeline
        }
    }
}

extension AppRouter: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            didReceive response: UNNotificationResponse) async {
        guard let id = response.notification.request.content.userInfo[Self.videoIDKey] as? String else { return }
        // The app is still coming forward here; the scene's phase going active opens it.
        await MainActor.run {
            self.pending.received(id)
            self.openPending()
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        // The app is in front after all: open the workout instead of showing a banner.
        guard let id = notification.request.content.userInfo[Self.videoIDKey] as? String else { return [.banner, .sound] }
        await MainActor.run {
            self.pending.received(id)
            self.openPending()
        }
        return []
    }
}
