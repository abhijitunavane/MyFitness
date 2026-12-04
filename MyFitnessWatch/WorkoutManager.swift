import HealthKit
import OSLog

private let log = Logger(subsystem: "com.abhicodes.myfitness.watchkitapp", category: "workout")

/// Runs the HealthKit workout on the watch: live heart rate and calories while the video plays,
/// each exercise saved as a segment, the whole workout saved to Health when the phone closes the player.
/// The rules (what counts as an exercise, when to send numbers) live in Shared and are tested there.
@MainActor
final class WorkoutManager: NSObject, ObservableObject {
    static let shared = WorkoutManager()

    @Published private(set) var metrics: LiveMetrics?
    /// The workout just saved, for the summary screen; cleared when the user is done with it.
    @Published var summary: WorkoutRecord?
    /// Called with numbers worth showing on the phone.
    var onMetrics: ((LiveMetrics) -> Void)?
    /// Called with the saved workout's numbers, for the phone's workout log.
    var onRecord: ((WorkoutRecord) -> Void)?

    private let store = HKHealthStore()
    private var session: HKWorkoutSession?
    private var builder: HKLiveWorkoutBuilder?
    private var recorder = SegmentRecorder()
    private var snapshot: WorkoutSnapshot?
    /// The phone's ID for this workout, kept after the phone closes the player (snapshot nil).
    private var workoutID = WorkoutSnapshot.unidentified
    private var timeline: WorkoutTimeline?
    private var ticker: Task<Void, Never>?
    private var isStarting = false
    private var startedAt: Date?
    /// Set between `end()` and HealthKit confirming the save, so ending happens once.
    private var isEnding = false

    var isRunning: Bool { session != nil }

    // MARK: Following the phone

    /// Called whenever the phone's workout changes (nil: the phone closed the player).
    func follow(_ snapshot: WorkoutSnapshot?, timeline: WorkoutTimeline?) {
        self.snapshot = snapshot
        if let snapshot, snapshot.workoutID != WorkoutSnapshot.unidentified { workoutID = snapshot.workoutID }
        if timeline != nil { self.timeline = timeline }
        if snapshot != nil, !isRunning { Task { await start() } }
        if snapshot == nil, isRunning { end() }
        update(now: Date())
    }

    /// Re-checks where the workout is: once a second, and whenever a snapshot arrives.
    private func update(now: Date) {
        guard let session, let builder, !isEnding else { return }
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
        let position = timeline?.position(at: snapshot.estimatedTime(at: now))
        recorder.update(segment: position?.segment, isPlaying: snapshot.isPlaying, at: now)
        addSegments(recorder.takeNew(), to: builder)

        switch (snapshot.isPlaying, session.state) {
        case (false, .running): session.pause()
        case (true, .paused): session.resume()
        default: break
        }
    }

    // MARK: Session lifecycle

    /// Starts the HealthKit workout. Safe to call more than once (the phone can launch the
    /// watch app with a workout configuration, and the first snapshot starts it too).
    func start() async {
        guard HKHealthStore.isHealthDataAvailable(), !isRunning, !isStarting else { return }
        isStarting = true
        defer { isStarting = false }
        do {
            try await store.requestAuthorization(toShare: [HKObjectType.workoutType()], read: Self.readTypes)
            let config = HKWorkoutConfiguration()
            config.activityType = .highIntensityIntervalTraining
            config.locationType = .indoor
            let session = try HKWorkoutSession(healthStore: store, configuration: config)
            let builder = session.associatedWorkoutBuilder()
            builder.dataSource = HKLiveWorkoutDataSource(healthStore: store, workoutConfiguration: config)
            session.delegate = self
            builder.delegate = self
            self.session = session
            self.builder = builder
            recorder = SegmentRecorder()
            metrics = nil
            summary = nil
            workoutID = snapshot?.workoutID ?? WorkoutSnapshot.unidentified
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
        ticker?.cancel()
        ticker = nil
        let now = Date()
        recorder.finish(at: now)
        addSegments(recorder.takeNew(), to: builder)
        if let timeline {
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
            self.session = nil
            self.builder = nil
            isEnding = false
        }
    }

    /// Builds the summary and sends the phone this workout's calories and heart rate.
    private func report(builder: HKLiveWorkoutBuilder, workout: HKWorkout?, end: Date) {
        guard let timeline, let startedAt else { return }
        var record = WorkoutRecord.video(id: workoutID, timeline: timeline, start: startedAt, end: end,
                                         segments: recorder.completed)
        if let workout { record.duration = workout.duration }      // without the paused time
        let bpm = HKUnit.count().unitDivided(by: .minute())
        record.averageHeartRate = builder.statistics(for: HKQuantityType(.heartRate))?.averageQuantity()?.doubleValue(for: bpm)
        record.activeEnergy = builder.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity()?.doubleValue(for: .kilocalorie())
        summary = record
        if workoutID != WorkoutSnapshot.unidentified { onRecord?(record) }
    }

    private func startTicker() {
        ticker?.cancel()
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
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

    private func received(heartRate: Double?, activeEnergy: Double?) {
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
        let heartRate = collectedTypes.contains(HKQuantityType(.heartRate))
            ? workoutBuilder.statistics(for: HKQuantityType(.heartRate))?.mostRecentQuantity()?.doubleValue(for: bpm)
            : nil
        let energy = collectedTypes.contains(HKQuantityType(.activeEnergyBurned))
            ? workoutBuilder.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity()?.doubleValue(for: .kilocalorie())
            : nil
        guard heartRate != nil || energy != nil else { return }
        Task { @MainActor in self.received(heartRate: heartRate, activeEnergy: energy) }
    }
}
