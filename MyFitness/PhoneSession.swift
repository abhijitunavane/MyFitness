import OSLog
import WatchConnectivity

private let log = Logger(subsystem: "com.abhicodes.myfitness", category: "watch-sync")

/// The phone's side of WatchConnectivity: sends where the workout is, receives the watch's buttons.
@MainActor
final class PhoneSession: NSObject {
    static let shared = PhoneSession()

    /// Set by the open player; the watch's Skip/Back/Pause go here.
    var onCommand: ((WatchCommand) -> Void)?
    private var lastSent: WorkoutSnapshot?

    func activate() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    /// Called often (every tick); only sends what `SnapshotThrottle` lets through.
    func offer(_ snapshot: WorkoutSnapshot) {
        guard SnapshotThrottle.shouldSend(snapshot, lastSent: lastSent) else { return }
        guard deliver(snapshot.message) else { return }
        lastSent = snapshot
    }

    func workoutEnded() {
        lastSent = nil
        onCommand = nil
        _ = deliver(WorkoutEnded.message)
    }

    /// A live message when the watch app is open, plus the application context so a
    /// watch app opened later starts from the latest state. Returns false if nothing could be sent.
    private func deliver(_ message: [String: Any]) -> Bool {
        guard WCSession.isSupported() else { return false }
        let session = WCSession.default
        guard session.activationState == .activated, session.isPaired, session.isWatchAppInstalled else { return false }
        do { try session.updateApplicationContext(message) } catch {
            log.error("updateApplicationContext failed: \(error.localizedDescription, privacy: .public)")
        }
        if session.isReachable {
            session.sendMessage(message, replyHandler: nil) { error in
                log.error("sendMessage failed: \(error.localizedDescription, privacy: .public)")
            }
        }
        return true
    }
}

extension PhoneSession: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        if let error { log.error("WCSession activation failed: \(error.localizedDescription, privacy: .public)") }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    /// Happens when the user switches to another watch; activate again for the new one.
    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        // The watch app just opened: make sure it gets the current state at once.
        guard session.isReachable else { return }
        Task { @MainActor in self.lastSent = nil }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        guard let command = WatchCommand(message: message) else { return }
        log.info("Watch sent \(command.rawValue, privacy: .public)")
        Task { @MainActor in self.onCommand?(command) }
    }
}
