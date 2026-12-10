import HealthKit
import OSLog
import WatchConnectivity
import WidgetKit

private let log = Logger(subsystem: "com.abhicodes.myfitness", category: "watch-sync")

/// The phone's side of WatchConnectivity: sends where the workout is, receives the watch's buttons.
@MainActor
final class PhoneSession: NSObject {
    static let shared = PhoneSession()

    /// Set by the open player; the watch's Skip/Back/Pause go here.
    var onCommand: ((WatchCommand) -> Void)?
    /// Set by the open player; live heart rate and calories from the watch's workout.
    var onMetrics: ((LiveMetrics) -> Void)?
    private let healthStore = HKHealthStore()
    private var lastSent: WorkoutSnapshot?
    /// The last snapshot or "ended" message, kept so the shared lists can be re-sent alongside it.
    private var contextBase: [String: Any] = [:]
    /// Drinks logged before the session finished activating (a reminder's button can launch the app).
    private var unsentWater: [WaterLogged] = []
    /// Today's drinks and Undos sent from here, sent again as the watch app comes to the front.
    private var waterJournal = WaterJournal.load() {
        didSet { waterJournal.save() }
    }

    func activate() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
        SkipStore.shared.onChange = { [weak self] in self?.syncSharedState() }
        WorkoutStore.shared.onChange = { [weak self] in self?.sendTimelines() }
        PlanSettings.shared.onChange = { [weak self] in self?.syncSharedState() }
        CueSettings.shared.onChange = { [weak self] in self?.syncSharedState() }
        WaterSettings.shared.onChange = { [weak self] in self?.syncSharedState() }
        DumbbellSettings.shared.onChange = { [weak self] in
            self?.syncSharedState()
            WidgetCenter.shared.reloadAllTimelines()   // the widgets' suggested weight follows your pairs
        }
    }

    /// Puts the "always skip" lists and the routine in the application context, so the watch's
    /// timer workouts skip the same exercises and its Home shows today's plan even when the
    /// phone isn't around.
    func syncSharedState() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated, session.isPaired, session.isWatchAppInstalled else { return }
        do { try session.updateApplicationContext(withSharedState(contextBase)) } catch {
            log.error("updateApplicationContext (shared state) failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func withSharedState(_ message: [String: Any]) -> [String: Any] {
        DumbbellSettings.shared.set.merged(into: WaterSettings.shared.plan.merged(into: CueSettings.shared.merged(
            into: PlanSync(PlanSettings.shared).merged(into: SkipStore.shared.all.merged(into: message)))))
    }

    /// Sends every workout to the watch, replacing any older list still waiting to go.
    /// Called when the Library changes and once each time the session activates.
    func sendTimelines() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated, session.isPaired, session.isWatchAppInstalled else { return }
        for transfer in session.outstandingUserInfoTransfers where TimelineSet.isTimelineSet(transfer.userInfo) {
            transfer.cancel()
        }
        session.transferUserInfo(TimelineSet(WorkoutStore.shared.all).message)
    }

    /// A drink or Undo here (Today, a reminder's button, the widget), so the watch's ring and
    /// complication catch up. Live if the watch app is open, queued otherwise.
    func send(_ water: WaterLogged) {
        guard WCSession.isSupported() else { return }
        waterJournal.record(water)
        let session = WCSession.default
        guard session.activationState == .activated else {
            unsentWater.append(water)
            return
        }
        guard session.isPaired, session.isWatchAppInstalled else { return }
        // Always queued (the app may be suspended any moment after a reminder's button or the
        // widget); a watch face with the water complication gets it at once, which also wakes the
        // watch app to redraw it. The watch ignores the second copy.
        if session.isComplicationEnabled, session.remainingComplicationUserInfoTransfers > 0 {
            session.transferCurrentComplicationUserInfo(water.message)
        } else {
            session.transferUserInfo(water.message)
        }
        if session.isReachable {
            session.sendMessage(water.message, replyHandler: nil) { error in
                log.error("sendMessage (water) failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    /// Today's drinks and Undos from here, all at once: the watch app has just come to the front,
    /// and a single drink sent while it was asleep may still be waiting in WatchConnectivity's queue.
    func sendWaterBatch() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        let drinks = waterJournal.today()
        guard !drinks.isEmpty, session.activationState == .activated, session.isReachable else { return }
        session.sendMessage(WaterJournal.batchMessage(drinks), replyHandler: nil) { error in
            log.error("sendMessage (water batch) failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Called often (every tick); only sends what `SnapshotThrottle` lets through.
    func offer(_ snapshot: WorkoutSnapshot) {
        guard SnapshotThrottle.shouldSend(snapshot, lastSent: lastSent) else { return }
        guard deliver(snapshot.message) else { return }
        lastSent = snapshot
    }

    /// Opens the watch app and starts its HealthKit workout, so heart rate and calories are
    /// recorded without having to open the app on the watch first.
    func startWatchWorkout() {
        guard HKHealthStore.isHealthDataAvailable(), WCSession.isSupported(),
              WCSession.default.activationState == .activated,
              WCSession.default.isPaired, WCSession.default.isWatchAppInstalled else { return }
        let config = HKWorkoutConfiguration()
        config.activityType = .highIntensityIntervalTraining
        config.locationType = .indoor
        healthStore.startWatchApp(with: config) { _, error in
            if let error { log.error("Couldn't start the watch workout: \(error.localizedDescription, privacy: .public)") }
        }
    }

    func workoutEnded() {
        lastSent = nil
        onCommand = nil
        onMetrics = nil
        _ = deliver(WorkoutEnded.message)
    }

    /// A live message when the watch app is open, plus the application context so a
    /// watch app opened later starts from the latest state. Returns false if nothing could be sent.
    private func deliver(_ message: [String: Any]) -> Bool {
        guard WCSession.isSupported() else { return false }
        let session = WCSession.default
        guard session.activationState == .activated, session.isPaired, session.isWatchAppInstalled else { return false }
        contextBase = message
        do { try session.updateApplicationContext(withSharedState(message)) } catch {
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
        Task { @MainActor in
            self.syncSharedState()
            self.sendTimelines()
            let water = self.unsentWater
            self.unsentWater = []
            water.forEach(self.send)
        }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    /// Happens when the user switches to another watch; activate again for the new one.
    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        // The watch app just opened: make sure it gets the current state at once.
        guard session.isReachable else { return }
        Task { @MainActor in
            self.lastSent = nil
            self.sendWaterBatch()
        }
    }

    /// The watch's numbers for a finished workout (and a weight picked on the watch), queued by
    /// WatchConnectivity so they arrive even if the phone app wasn't running.
    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) {
        if receiveRecord(userInfo) { return }
        if receiveWater(userInfo) { return }
        receiveOpenRequest(userInfo)
    }

    /// Returns false if `info` isn't a request to open a video.
    @discardableResult
    nonisolated private func receiveOpenRequest(_ info: [String: Any]) -> Bool {
        guard let request = OpenVideoRequest(message: info) else { return false }
        log.info("Watch asked to open \(request.videoID, privacy: .public)")
        Task { @MainActor in AppRouter.shared.open(request) }
        return true
    }

    /// A drink or Undo on the watch: update Today and take away today's reminder if on track.
    /// Returns false if `info` isn't one.
    @discardableResult
    nonisolated private func receiveWater(_ info: [String: Any]) -> Bool {
        guard let drinks = WaterLogged(message: info).map({ [$0] }) ?? WaterJournal.batch(from: info) else { return false }
        Task { @MainActor in
            // Counted at once: the watch's Health sample reaches this phone later.
            // Only new ones: a re-sent morning drink mustn't cancel a reminder snoozed since.
            let new = drinks.filter { WaterTracker.shared.receive($0) }
            guard !new.isEmpty else { return }
            for logged in new { WaterReminders.shared.drinkLogged(logged) }
            WaterReminders.shared.refreshAndReschedule()
        }
        return true
    }

    /// Returns false if `info` isn't a workout record.
    @discardableResult
    nonisolated private func receiveRecord(_ info: [String: Any]) -> Bool {
        guard let record = WorkoutRecord(userInfo: info) else { return false }
        guard record.id != WorkoutSnapshot.unidentified else { return true }
        log.info("Watch sent its record of \(record.title, privacy: .public)")
        Task { @MainActor in
            let log = WorkoutLog.shared
            // The phone decides what's worth logging; a watch-only workout is kept on its own merits.
            guard log.record(record.id) != nil || record.isWorthKeeping else { return }
            log.upsert(record)
        }
        return true
    }

    /// The watch app came to the front and asks for today's drinks from here.
    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any],
                             replyHandler: @escaping ([String: Any]) -> Void) {
        guard WaterJournal.isRequest(message) else {
            replyHandler([:])
            self.session(session, didReceiveMessage: message)
            return
        }
        Task { @MainActor in replyHandler(WaterJournal.batchMessage(self.waterJournal.today())) }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        if receiveRecord(message) { return }
        if receiveOpenRequest(message) { return }
        if receiveWater(message) { return }
        if let metrics = LiveMetrics(message: message) {
            Task { @MainActor in self.onMetrics?(metrics) }
            return
        }
        guard let command = WatchCommand(message: message) else { return }
        log.info("Watch sent \(command.rawValue, privacy: .public)")
        Task { @MainActor in self.onCommand?(command) }
    }
}
