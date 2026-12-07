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
    /// Set by the player while it's open, so a request from the watch never replaces a workout.
    var workoutInProgress = false
    /// When the last workout screen was opened: for a few seconds after, a request for the same
    /// video is a repeat (a second tap, queued taps) while the player is still coming up.
    private var shownAt: Date?

    /// The video whose screen is still coming up, if any.
    private var opening: String? {
        guard let shownAt, Date().timeIntervalSince(shownAt) < 10 else { return nil }
        return requested?.videoID
    }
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
        guard request.shouldOpen(now: Date(), workoutInProgress: workoutInProgress, showing: opening) else {
            log.info("Not opening \(request.videoID, privacy: .public): stale, already showing, or a workout is playing")
            return
        }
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

    /// Opens a video asked for while the app was coming forward. `sceneIsActive`: the scene
    /// says it's in front (UIApplication's own state can lag behind it).
    func openPending(sceneIsActive: Bool = false) {
        let active = sceneIsActive || UIApplication.shared.applicationState == .active
        guard let id = pending.take(appIsActive: active), let timeline = WorkoutTimeline.find(id) else { return }
        log.info("Opening \(id, privacy: .public) from the notification")
        // A sheet asked for in the same moment the app's first screen appears (a launch from the
        // notification) can be dropped by SwiftUI: give the window a moment first.
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(600))
            guard !self.workoutInProgress, self.opening != id else { return }
            self.show(timeline)
        }
    }

    /// Siri's "start today's workout": like a request from the watch, never over a playing workout.
    func openFromSiri(_ timeline: WorkoutTimeline) {
        guard !workoutInProgress, opening != timeline.videoID else { return }
        show(timeline)
    }

    /// Shows the workout, replacing one already shown (setting the same sheet twice shows nothing).
    private func show(_ timeline: WorkoutTimeline) {
        shownAt = Date()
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
