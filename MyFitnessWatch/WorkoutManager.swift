import HealthKit
import OSLog
import WatchKit
import WidgetKit

private let log = Logger(subsystem: "com.abhicodes.myfitness.watchkitapp", category: "workout")

/// Runs the HealthKit workout on the watch: live heart rate and calories while the video plays,
/// each exercise saved as a segment, the whole workout saved to Health when the phone closes the player.
/// The rules (what counts as an exercise, when to send numbers) live in Shared and are tested there.
@MainActor
final class WorkoutManager: NSObject, ObservableObject {
    static let shared = WorkoutManager()

    /// What the watch's workout is following.
    enum Activity: Equatable {
        /// The phone's video (snapshots come from the phone).
        case video
        /// A video's workout run as a timer on the watch (snapshots come from `TimerWorkout`).
        case timer
        /// A walk started on the watch; ends with its End button.
        case walk(brisk: Bool)
    }

    @Published private(set) var metrics: LiveMetrics?
    /// The running activity; nil when no workout is running.
    @Published private(set) var activity: Activity?
    @Published private(set) var startedAt: Date?
    /// The workout just saved, for the summary screen; cleared when the user is done with it.
    @Published var summary: WorkoutRecord?
    /// Called with numbers worth showing on the phone.
    var onMetrics: ((LiveMetrics) -> Void)?
    /// Called with the saved workout's numbers, for the phone's workout log.
    var onRecord: ((WorkoutRecord) -> Void)?
    /// Asks whoever drives the workout to close it: the phone's player (which saves its side) for a
    /// video, the watch's own timer for a timer workout.
    var onEndRequested: ((Activity) -> Void)?
    /// Paused 10 minutes: the watch asks "Still working out?".
    @Published private(set) var isAskingStillWorkingOut = false
    private var idle = IdleCheck()
    private var finishEnder = FinishedWorkoutEnder(grace: 5)
    private var endResender = EndResender(interval: 5)

    private let store = HKHealthStore()
    private var session: HKWorkoutSession?
    private var builder: HKLiveWorkoutBuilder?
    private var recorder = SegmentRecorder()
    private var heartRates = HeartRateTrack()
    private var snapshot: WorkoutSnapshot?
    /// The phone's ID for this workout, kept after the phone closes the player (snapshot nil).
    private var workoutID = WorkoutSnapshot.unidentified
    private var timeline: WorkoutTimeline? {
        // Each exercise's dumbbells, for "Rest. Next, Thrusters, 5 kilos".
        didSet { if timeline != oldValue { weights = timeline?.plannedWeights() ?? [:] } }
    }
    private var weights: [Int: Double] = [:]
    private var ticker: Task<Void, Never>?
    private var isStarting = false
    /// Set between `end()` and HealthKit confirming the save, so ending happens once.
    private var isEnding = false
    /// So a workout watchOS ended by itself isn't restarted by the phone's next snapshot.
    private var ended = EndedWorkouts()
    /// Turns the video time into cues (see `CueSchedule`). Updates come every half second, a
    /// little more after a slow snapshot: anything longer than 2.5 s is a seek.
    private var cues = CueTracker(maxStep: 2.5)
    private let speech = WatchSpeechCoach()

    var isRunning: Bool { session != nil }
    var isWalk: Bool { if case .walk = activity { return true } else { return false } }

    // MARK: Following the phone

    /// Called whenever the followed workout changes (nil: the phone closed the player, or the
    /// watch's timer workout ended). A walk ignores the phone's snapshots.
    func follow(_ snapshot: WorkoutSnapshot?, timeline: WorkoutTimeline?, activity: Activity = .video) {
        if isWalk { return }
        if isRunning, self.activity != activity { return }       // the other source's workout is running
        self.snapshot = snapshot
        if let snapshot, snapshot.workoutID != WorkoutSnapshot.unidentified { workoutID = snapshot.workoutID }
        if timeline != nil { self.timeline = timeline }
        if let snapshot, !isRunning, ended.allowsStart(snapshot.workoutID) { Task { await start(activity) } }
        if snapshot == nil, isRunning { end() }
        if let snapshot, !isRunning, activity == .video,
           endResender.shouldAsk(workoutID: snapshot.workoutID, ended: ended, finished: isAtEnd(snapshot), at: Date()) {
            onEndRequested?(.video)
        }
        update(now: Date())
    }

    private func isAtEnd(_ snapshot: WorkoutSnapshot) -> Bool {
        timeline?.position(at: snapshot.estimatedTime(at: Date()), skipping: Set(snapshot.skipped)).phase == .finished
    }

    /// Re-checks where the workout is: once a second, and whenever a snapshot arrives.
    private func update(now: Date) {
        guard let session, let builder, !isEnding else { return }
        if isWalk { return }
        guard let snapshot else {
            // Launched by the phone before its first snapshot: wait, but not forever.
            if let startedAt, now.timeIntervalSince(startedAt) > WorkoutSnapshot.maxAge { end() }
            return
        }
        if snapshot.isStale(at: now) {
            // The phone stopped talking long ago (killed mid-workout): save what we have.
            log.info("Phone went quiet, ending workout")
            end()
            return
        }
        let time = snapshot.estimatedTime(at: now)
        let position = timeline?.position(at: time)
        recorder.update(segment: position?.segment, isPlaying: snapshot.isPlaying, at: now)
        playCues(at: time, snapshot: snapshot)
        addSegments(recorder.takeNew(), to: builder)

        // The video reached its end: finish without waiting for End (after the "done" cue).
        if finishEnder.shouldEnd(finished: position?.phase == .finished, at: now) {
            log.info("Video finished, ending workout")
            if activity == .video { onEndRequested?(.video) }
            end()
            return
        }

        switch idle.update(isPlaying: snapshot.isPlaying, at: now) {
        case .ask:
            if CueSettings.shared.haptics { WKInterfaceDevice.current().play(.notification) }
        case .end:
            log.info("No answer to Still working out, ending workout")
            endFromWatch()
            return
        case .none: break
        }
        if isAskingStillWorkingOut != idle.isAsking { isAskingStillWorkingOut = idle.isAsking }

        switch (snapshot.isPlaying, session.state) {
        case (false, .running): session.pause()
        case (true, .paused): session.resume()
        default: break
        }
    }

    /// "Keep going": ask again after another 10 minutes paused.
    func keepGoing() {
        idle.keepGoing(at: Date())
        isAskingStillWorkingOut = false
    }

    /// "End and save", or no answer: closes the video or timer too, then saves.
    func endFromWatch() {
        isAskingStillWorkingOut = false
        if activity == .video { endResender.endedOnWatch(workoutID) }
        if let activity, activity != .walk(brisk: true), activity != .walk(brisk: false) { onEndRequested?(activity) }
        end()
    }

    // MARK: Session lifecycle

    /// Starts the HealthKit workout. Safe to call more than once (the phone can launch the
    /// watch app with a workout configuration, and the first snapshot starts it too).
    func start(_ activity: Activity = .video) async {
        guard HKHealthStore.isHealthDataAvailable(), !isRunning, !isStarting else { return }
        isStarting = true
        defer { isStarting = false }
        do {
            try await store.requestAuthorization(toShare: [HKObjectType.workoutType()], read: Self.readTypes)
            let config = HKWorkoutConfiguration()
            if case .walk = activity {
                config.activityType = .walking
                config.locationType = .outdoor
            } else {
                config.activityType = .highIntensityIntervalTraining
                config.locationType = .indoor
            }
            let session = try HKWorkoutSession(healthStore: store, configuration: config)
            let builder = session.associatedWorkoutBuilder()
            builder.dataSource = HKLiveWorkoutDataSource(healthStore: store, workoutConfiguration: config)
            session.delegate = self
            builder.delegate = self
            self.session = session
            self.builder = builder
            recorder = SegmentRecorder()
            heartRates = HeartRateTrack()
            cues = CueTracker(maxStep: 2.5)
            finishEnder = FinishedWorkoutEnder(grace: 5)
            idle = IdleCheck()
            isAskingStillWorkingOut = false
            metrics = nil
            summary = nil
            if case .walk = activity {
                workoutID = UUID()
                snapshot = nil
            } else {
                workoutID = snapshot?.workoutID ?? WorkoutSnapshot.unidentified
            }
            self.activity = activity
            let now = Date()
            startedAt = now
            session.startActivity(with: now)
            try await builder.beginCollection(at: now)
            startTicker()
            log.info("Workout started")
        } catch {
            log.error("Couldn't start workout: \(error.localizedDescription, privacy: .public)")
            session = nil
            builder = nil
        }
    }

    /// Ends the session; saving happens when HealthKit reports it ended (see the delegate).
    func end() {
        guard let session, let builder, !isEnding else { return }
        isEnding = true
        isAskingStillWorkingOut = false
        ticker?.cancel()
        ticker = nil
        let now = Date()
        recorder.finish(at: now)
        addSegments(recorder.takeNew(), to: builder)
        if !isWalk, let timeline {
            builder.addMetadata([Self.videoIDKey: timeline.videoID, Self.titleKey: timeline.title]) { _, error in
                if let error { log.error("Couldn't add metadata: \(error.localizedDescription, privacy: .public)") }
            }
        }
        session.end()
    }

    private func save(session: HKWorkoutSession, builder: HKLiveWorkoutBuilder, at date: Date) async {
        do {
            try await builder.endCollection(at: date)
            let workout = try await builder.finishWorkout()
            log.info("Workout saved: \(workout?.duration ?? 0, privacy: .public) s")
            report(builder: builder, workout: workout, end: date)
        } catch {
            log.error("Couldn't save workout: \(error.localizedDescription, privacy: .public)")
        }
        if self.session === session {
            ended.markEnded(workoutID)
            self.session = nil
            self.builder = nil
            isEnding = false
            activity = nil
        }
    }

    /// Builds the summary and sends the phone this workout's calories and heart rate.
    private func report(builder: HKLiveWorkoutBuilder, workout: HKWorkout?, end: Date) {
        guard let startedAt else { return }
        var record: WorkoutRecord
        switch activity {
        case .walk(let brisk)?:
            record = .walk(id: workoutID, brisk: brisk, start: startedAt, end: end)
        case .timer?, .video?, nil:
            guard let timeline else { return }
            record = .video(id: workoutID, timeline: timeline, start: startedAt, end: end,
                            segments: recorder.completed, kind: activity == .timer ? .timer : .video)
        }
        if let workout { record.duration = workout.duration }      // without the paused time
        if record.kind != .walk {
            let results = heartRates.results(for: recorder.completed, timeline: timeline)
            if !results.isEmpty { record.exercises = results }
        }
        let bpm = HKUnit.count().unitDivided(by: .minute())
        record.averageHeartRate = builder.statistics(for: HKQuantityType(.heartRate))?.averageQuantity()?.doubleValue(for: bpm)
        record.activeEnergy = builder.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity()?.doubleValue(for: .kilocalorie())
        // Opening a video and closing it again isn't a workout (the same rule as the phone's log).
        guard record.isWorthKeeping else { return }
        summary = record
        // Any workout counts as training today, whatever the plan said; credited to the day it ended.
        DoneDays.shared.markDone(end)
        WidgetCenter.shared.reloadAllTimelines()
        if workoutID != WorkoutSnapshot.unidentified { onRecord?(record) }
    }

    /// Each coaching cue (countdown, go, rest, done) spoken, and a tap on the wrist, when switched on.
    private func playCues(at time: Double, snapshot: WorkoutSnapshot) {
        guard let timeline else { return }
        let fired = cues.update(timeline, time: time, isPlaying: snapshot.isPlaying, skipping: Set(snapshot.skipped),
                                weights: weights)
        if CueSettings.shared.speech { speech.speak(fired) }
        guard CueSettings.shared.haptics, let cue = fired.last else { return }
        let haptic: WKHapticType = switch cue {
        case .countdown: .click
        case .go: .start
        case .rest: .stop
        case .finished: .success
        }
        WKInterfaceDevice.current().play(haptic)
    }

    private func startTicker() {
        ticker?.cancel()
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                // Twice a second, so countdown taps land close to the video's seconds.
                try? await Task.sleep(for: .milliseconds(500))
                self?.update(now: Date())
            }
        }
    }

    private func addSegments(_ segments: [RecordedSegment], to builder: HKLiveWorkoutBuilder) {
        guard !segments.isEmpty else { return }
        let events = segments.map {
            HKWorkoutEvent(type: .segment, dateInterval: DateInterval(start: $0.start, end: $0.end),
                           metadata: [Self.exerciseKey: $0.name, Self.exerciseNumberKey: $0.exerciseNumber])
        }
        builder.addWorkoutEvents(events) { _, error in
            if let error { log.error("Couldn't add segments: \(error.localizedDescription, privacy: .public)") }
        }
    }

    // MARK: Live numbers

    private func received(heartRate: Double?, activeEnergy: Double?, measuredAt: Date? = nil) {
        if let heartRate, !isEnding { heartRates.add(heartRate, at: measuredAt ?? Date()) }
        let new = LiveMetrics(heartRate: heartRate ?? metrics?.heartRate,
                              activeEnergy: activeEnergy ?? metrics?.activeEnergy ?? 0,
                              sentAt: Date())
        let shouldSend = MetricsThrottle.shouldSend(new, lastSent: metrics)
        metrics = new
        if shouldSend { onMetrics?(new) }
    }

    private static let readTypes: Set<HKObjectType> = [
        HKQuantityType(.heartRate), HKQuantityType(.activeEnergyBurned),
    ]
    private static let videoIDKey = "MyFitnessVideoID"
    private static let titleKey = "MyFitnessWorkoutTitle"
    private static let exerciseKey = "MyFitnessExercise"
    private static let exerciseNumberKey = "MyFitnessExerciseNumber"
}

extension WorkoutManager: HKWorkoutSessionDelegate {
    nonisolated func workoutSession(_ session: HKWorkoutSession, didChangeTo toState: HKWorkoutSessionState,
                                    from fromState: HKWorkoutSessionState, date: Date) {
        guard toState == .ended else { return }
        let builder = session.associatedWorkoutBuilder()
        Task { @MainActor in await self.save(session: session, builder: builder, at: date) }
    }

    nonisolated func workoutSession(_ session: HKWorkoutSession, didFailWithError error: Error) {
        log.error("Workout session failed: \(error.localizedDescription, privacy: .public)")
    }
}

extension WorkoutManager: HKLiveWorkoutBuilderDelegate {
    nonisolated func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}

    nonisolated func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder, didCollectDataOf collectedTypes: Set<HKSampleType>) {
        let bpm = HKUnit.count().unitDivided(by: .minute())
        let hrStats = collectedTypes.contains(HKQuantityType(.heartRate)) ? workoutBuilder.statistics(for: HKQuantityType(.heartRate)) : nil
        let heartRate = hrStats?.mostRecentQuantity()?.doubleValue(for: bpm)
        // When the reading was taken: it can arrive a few seconds late.
        let measuredAt = hrStats?.mostRecentQuantityDateInterval()?.end
        let energy = collectedTypes.contains(HKQuantityType(.activeEnergyBurned))
            ? workoutBuilder.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity()?.doubleValue(for: .kilocalorie())
            : nil
        guard heartRate != nil || energy != nil else { return }
        Task { @MainActor in self.received(heartRate: heartRate, activeEnergy: energy, measuredAt: measuredAt) }
    }
}
