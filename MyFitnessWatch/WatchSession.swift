import OSLog
import WatchConnectivity
import WatchKit
import WidgetKit

private let log = Logger(subsystem: "com.abhicodes.myfitness.watchkitapp", category: "watch-sync")

/// The watch's side of WatchConnectivity: follows the phone's workout and sends Skip/Back/Pause.
@MainActor
final class WatchSession: NSObject, ObservableObject {
    /// One for the app: the app delegate activates it at launch, also in the background, so a
    /// drink logged on the phone reaches the water complication without opening the app.
    static let shared = WatchSession()

    /// Where the phone's workout is; nil when no video workout is open on the phone.
    @Published private(set) var snapshot: WorkoutSnapshot?
    /// The bundled timeline for `snapshot`'s video; nil for a video the watch doesn't know.
    @Published private(set) var timeline: WorkoutTimeline?
    @Published private(set) var isReachable = false

    func activate() {
        // onAppear can run more than once; activating an active session again is pointless.
        guard WCSession.isSupported(), WCSession.default.activationState != .activated else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    /// Returns false if the phone can't be reached right now.
    @discardableResult
    func send(_ command: WatchCommand) -> Bool {
        let session = WCSession.default
        guard session.activationState == .activated, session.isReachable else {
            log.info("Not sending \(command.rawValue, privacy: .public): iPhone not reachable")
            return false
        }
        log.info("Sending \(command.rawValue, privacy: .public)")
        session.sendMessage(command.message, replyHandler: nil) { error in
            log.error("sendMessage failed: \(error.localizedDescription, privacy: .public)")
        }
        return true
    }

    /// Asks the phone to open a video workout: it opens at once if the app is in front,
    /// otherwise the phone shows a notification to tap.
    func send(_ request: OpenVideoRequest) {
        let session = WCSession.default
        guard session.activationState == .activated else { return }
        if session.isReachable {
            session.sendMessage(request.message, replyHandler: nil) { error in
                log.error("sendMessage (open video) failed: \(error.localizedDescription, privacy: .public)")
            }
        } else {
            session.transferUserInfo(request.message)
        }
        log.info("Asked iPhone to open \(request.videoID, privacy: .public)")
    }

    /// Heart rate and calories for the phone's stat tiles; dropped if the phone isn't reachable.
    func send(_ metrics: LiveMetrics) {
        let session = WCSession.default
        guard session.activationState == .activated, session.isReachable else { return }
        session.sendMessage(metrics.message, replyHandler: nil) { error in
            log.error("sendMessage (metrics) failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// A finished workout's numbers for the phone's log. Queued, so it arrives even if the phone
    /// app isn't running or reachable right now.
    func send(_ record: WorkoutRecord) {
        guard WCSession.default.activationState == .activated else { return }
        WCSession.default.transferUserInfo(record.userInfo)
        // Faster when the phone app is open (and the queued copy merges harmlessly).
        if WCSession.default.isReachable {
            WCSession.default.sendMessage(record.userInfo, replyHandler: nil) { error in
                log.error("sendMessage (record) failed: \(error.localizedDescription, privacy: .public)")
            }
        }
        log.info("Sent record of \(record.title, privacy: .public)")
    }

    /// Drinks logged before the session finished activating.
    private var unsentWater: [WaterLogged] = []
    /// Today's drinks and Undos sent from here, sent again as the phone becomes reachable.
    private var waterJournal = WaterJournal.load() {
        didSet { waterJournal.save() }
    }

    /// Coming to the front: asks the phone for today's drinks from there (one sent while this app
    /// was asleep may still be queued), and sends ours the same way.
    func catchUpWater() {
        let session = WCSession.default
        guard session.activationState == .activated, session.isReachable else { return }
        session.sendMessage(WaterJournal.request, replyHandler: { reply in
            _ = Self.receiveWater(reply)
        }, errorHandler: { error in
            log.error("sendMessage (water request) failed: \(error.localizedDescription, privacy: .public)")
        })
        let drinks = waterJournal.today()
        guard !drinks.isEmpty else { return }
        session.sendMessage(WaterJournal.batchMessage(drinks), replyHandler: nil) { error in
            log.error("sendMessage (water batch) failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// A drink or Undo here, so the phone's Today, widget and reminder catch up. Always queued, and
    /// live too if the phone is reachable (it wakes the phone app); the phone ignores the second copy.
    func send(_ water: WaterLogged) {
        waterJournal.record(water)
        let session = WCSession.default
        guard session.activationState == .activated else {
            unsentWater.append(water)
            return
        }
        session.transferUserInfo(water.message)
        if session.isReachable {
            session.sendMessage(water.message, replyHandler: nil) { error in
                log.error("sendMessage (water) failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    nonisolated fileprivate enum Update: Sendable { case snapshot(WorkoutSnapshot), ended }

    fileprivate func apply(_ update: Update) {
        switch update {
        case .ended:
            snapshot = nil
            timeline = nil
        case .snapshot(let s):
            guard s.supersedes(snapshot) else { return }
            if timeline?.videoID != s.videoID { timeline = WorkoutTimeline.find(s.videoID) }
            snapshot = s
        }
    }

    /// The phone's "always skip" lists and workouts, for the watch's list and timer workouts.
    nonisolated fileprivate static func receiveSharedState(_ context: [String: Any]) {
        let lists = SkipLists(message: context)
        let timelines = TimelineSet(message: context)
        let plan = PlanSync(message: context)
        Task { @MainActor in
            if let plan, plan != PlanSync(PlanSettings.shared) {
                PlanSettings.shared.apply(plan)
                WidgetCenter.shared.reloadAllTimelines()
            }
            if let lists, lists != SkipStore.shared.all { SkipStore.shared.replaceAll(with: lists) }
            CueSettings.shared.apply(message: context)
            WaterSettings.shared.apply(message: context)
            let pairs = DumbbellSettings.shared.set
            DumbbellSettings.shared.apply(message: context)
            // The complication's "3 kg · 35 min" follows your pairs.
            if DumbbellSettings.shared.set != pairs { WidgetCenter.shared.reloadAllTimelines() }
            if let timelines, timelines.timelines != WorkoutStore.shared.all {
                WorkoutStore.shared.replaceAll(with: timelines.timelines)
            }
        }
    }

    nonisolated fileprivate static func update(from message: [String: Any]) -> Update? {
        if WorkoutEnded.matches(message) { return .ended }
        return WorkoutSnapshot(message: message).map(Update.snapshot)
    }
}

extension WatchSession: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        if let error { log.error("WCSession activation failed: \(error.localizedDescription, privacy: .public)") }
        // Whatever the phone last sent while this app wasn't running, unless it was left behind long ago.
        let context = session.receivedApplicationContext
        Self.receiveSharedState(context)
        var update = Self.update(from: context)
        if case .snapshot(let s) = update, s.isStale(at: Date()) { update = nil }
        let reachable = session.isReachable
        Task { @MainActor in
            self.isReachable = reachable
            if let update { self.apply(update) }
            let water = self.unsentWater
            self.unsentWater = []
            water.forEach(self.send)
            // Not on a background wake (a complication update): only when the app is in front.
            if WKApplication.shared().applicationState == .active { self.catchUpWater() }
        }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        let reachable = session.isReachable
        Task { @MainActor in
            self.isReachable = reachable
            if reachable, WKApplication.shared().applicationState == .active { self.catchUpWater() }
        }
    }

    /// A drink or Undo on the phone (Today, a reminder's button, the widget): counted at once,
    /// before Health sync brings it here. Returns false if `info` isn't one.
    nonisolated fileprivate static func receiveWater(_ info: [String: Any]) -> Bool {
        guard let drinks = WaterLogged(message: info).map({ [$0] }) ?? WaterJournal.batch(from: info) else { return false }
        Task { @MainActor in
            drinks.forEach { WaterTracker.shared.receive($0) }
            await WaterTracker.shared.refresh()
        }
        return true
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        if Self.receiveWater(message) { return }
        // A live message means the phone is reachable, even if no reachability change was delivered.
        let reachable = session.isReachable
        guard let update = Self.update(from: message) else { return }
        Task { @MainActor in
            self.isReachable = reachable
            self.apply(update)
        }
    }

    /// The phone's workouts (sent whenever its Library changes).
    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) {
        if Self.receiveWater(userInfo) { return }
        Self.receiveSharedState(userInfo)
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext context: [String: Any]) {
        Self.receiveSharedState(context)
        guard let update = Self.update(from: context) else { return }
        Task { @MainActor in self.apply(update) }
    }
}
