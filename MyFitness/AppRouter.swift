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

    /// The workout sheet: a fresh one (which starts its player) for every opening.
    @Published private(set) var sheet = WorkoutSheetQueue<WorkoutTimeline>()
    /// Set by the player while it's open, so a request from the watch never replaces a workout.
    /// When it closes, asking again starts a new one at once.
    var workoutInProgress = false {
        didSet { if !workoutInProgress { shownAt = nil } }
    }
    /// When the last workout screen was opened: for a few seconds after, a request for the same
    /// video is a repeat (a second tap, queued taps) while the player is still coming up.
    private var shownAt: Date?

    /// The video whose screen is still coming up, if any (not once it's been closed).
    private var opening: String? {
        guard let shownAt, Date().timeIntervalSince(shownAt) < 10 else { return nil }
        return sheet.upcoming?.videoID
    }
    /// A video asked for while the app wasn't in front yet (a notification tap); opened by
    /// `openPending()` once it is.
    private var pending = PendingOpen()

    private static let videoIDKey = "videoID"

    /// Counts taps on the Live Activity's Resume button; the open player plays its video on each.
    @Published private(set) var resumeRequests = 0

    /// The Live Activity's Resume button. With no workout open (the app was closed) it just opens the app.
    func openURL(_ url: URL) {
        guard WorkoutActivityLink.isResume(url), workoutInProgress else { return }
        resumeRequests += 1
    }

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

    /// Shows the workout as a new sheet. One already up (after a workout, with its summary) is
    /// closed first; the new one opens when SwiftUI says the old one has gone.
    private func show(_ timeline: WorkoutTimeline) {
        shownAt = Date()
        sheet.open(timeline)
        guard sheet.isWaiting else { return }
        let wait = sheet.wait
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))     // in case the old one never reports going
            self.sheet.stopWaiting(wait)
        }
    }

    /// The sheet's onDismiss.
    func sheetDismissed() { sheet.dismissed() }
    /// The sheet was swiped away or closed from inside.
    func sheetClosedByUser() { sheet.closedByUser() }
}

extension AppRouter: UNUserNotificationCenterDelegate {
    // The completion-handler forms, with the handler called on the main thread: UIKit asserts
    // (and the app crashed on a tap) when the async forms finish on a background thread.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        // A water reminder's button: log a drink or snooze, without opening the app.
        if response.notification.request.content.categoryIdentifier == WaterReminderAction.categoryID {
            let action = response.actionIdentifier
            DispatchQueue.main.async {
                Task { @MainActor in
                    await WaterReminders.shared.handle(actionIdentifier: action)
                    completionHandler()
                }
            }
            return
        }
        let id = response.notification.request.content.userInfo[Self.videoIDKey] as? String
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                // The app may still be coming forward; the scene's phase going active opens it.
                if let id { self.pending.received(id); self.openPending() }
            }
            completionHandler()
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        // The app is in front after all: open the workout instead of showing a banner.
        let id = notification.request.content.userInfo[Self.videoIDKey] as? String
        DispatchQueue.main.async {
            guard let id else { completionHandler([.banner, .sound]); return }
            MainActor.assumeIsolated {
                self.pending.received(id)
                self.openPending()
            }
            completionHandler([])
        }
    }
}
