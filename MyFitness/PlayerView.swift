import SwiftUI

/// The "Video workout" screen from the design.
struct PlayerView: View {
    let timeline: WorkoutTimeline
    /// Set when the player closes, if the workout is worth logging (it has also been logged).
    @Binding var finished: WorkoutRecord?
    @StateObject private var clock = PlaybackClock()
    @ObservedObject private var skips = SkipStore.shared
    /// Identifies this workout to the watch (and later to the workout log).
    @State private var workoutID = UUID()
    /// Heart rate and calories from the watch; nil until it sends some.
    @State private var metrics: LiveMetrics?
    /// The exercises actually done, for the workout log.
    @State private var recorder = SegmentRecorder()
    @State private var openedAt = Date()
    @State private var logged = false
    /// Made once, on appear (a default value would build a new synthesizer on every re-render).
    /// The lock screen and Dynamic Island view of this workout.
    @State private var liveActivity: WorkoutActivityController?
    /// How long YouTube gets to become ready before the workout runs as a timer.
    private let loadTimeout: Duration = .seconds(12)
    /// Drives the clock: counts on between the video's 0.25 s time reports, and runs timer-only mode.
    /// Every 0.1 s so the countdown turns over within a tenth of a second of the video's.
    /// Kept as a property so re-renders don't restart it.
    private let ticker = Timer.publish(every: 0.1, on: .main, in: .common).autoconnect()
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    init(timeline: WorkoutTimeline, finished: Binding<WorkoutRecord?>) {
        self.timeline = timeline
        self._finished = finished
        _weights = State(initialValue: timeline.plannedWeights())
    }

    /// Each exercise's dumbbells for today, by number (set once, as the workout opens).
    @State private var weights: [Int: Double]

    private var skipped: Set<Int> { skips.skipped(timeline.videoID) }

    var body: some View {
        let pos = timeline.position(at: clock.time, skipping: skipped)
        VStack(spacing: 0) {
            topBar
            video
            SegmentStrip(timeline: timeline, time: clock.time, skipped: skipped)
                .padding(.horizontal, 16).padding(.top, 10)
            current(pos).padding(.horizontal, 20).padding(.top, 16)
            stats.padding(.horizontal, 20).padding(.top, 14)
            upNext(pos).padding(.horizontal, 20).padding(.top, 16)
            Spacer(minLength: 0)
            controls(pos).padding(.horizontal, 20).padding(.bottom, 12)
        }
        .background(Theme.background)
        .foregroundStyle(.white)
        .preferredColorScheme(.dark)
        .toolbar(.hidden, for: .navigationBar)
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
            if liveActivity == nil { liveActivity = WorkoutActivityController() }
            PhoneSession.shared.onCommand = { command in handle(command) }
            PhoneSession.shared.onMetrics = { metrics = $0 }
            AppRouter.shared.workoutInProgress = true
            PhoneSession.shared.startWatchWorkout()
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            liveActivity?.end()
            AppRouter.shared.workoutInProgress = false
            PhoneSession.shared.workoutEnded()
            logWorkout()      // already done by close(); this catches any other way out
        }
        .task {
            // A cancelled sleep (screen closed) must not switch to timer mode.
            guard (try? await Task.sleep(for: loadTimeout)) != nil else { return }
            clock.loadTimedOut()
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .background else { return }
            // The exercise stops here: the clock doesn't tick while away, so it isn't timed until the return.
            recorder.update(segment: nil, isPlaying: false, at: Date())
            clock.enteredBackground()
            liveActivity?.freeze()
        }
        // Resume on the lock screen: play again once the web view is back in front.
        .onReceive(AppRouter.shared.$resumeRequests.dropFirst()) { _ in
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(500))
                clock.play()
            }
        }
        .onReceive(ticker) { now in
            clock.tick(now: now)
            if let target = timeline.autoSkipTarget(at: clock.time, skipping: skipped) { clock.seek(to: target) }
            recorder.update(segment: timeline.position(at: clock.time).segment,
                            isPlaying: clock.isPlaying && clock.mode != .loading, at: now)
            // Not while away: YouTube's paused report may still be on its way, which would
            // un-freeze the card for a moment.
            if clock.mode != .loading, scenePhase == .active {
                liveActivity?.update(timeline, time: clock.time, isPlaying: clock.isPlaying, skipping: skipped)
            }
            // While loading, isPlaying is only the intent: the video isn't moving yet.
            PhoneSession.shared.offer(WorkoutSnapshot(videoID: timeline.videoID, time: clock.time,
                                                      isPlaying: clock.isPlaying && clock.mode != .loading,
                                                      sentAt: now, workoutID: workoutID,
                                                      skipped: skipped.sorted()))
        }
    }

    /// Logs what was done; the watch adds calories and heart rate under the same workout ID.
    private func logWorkout() {
        guard !logged else { return }
        logged = true
        let now = Date()
        recorder.finish(at: now)
        var record = WorkoutRecord.video(id: workoutID, timeline: timeline, start: openedAt, end: now,
                                       segments: recorder.completed)
        guard record.isWorthKeeping else { return }
        // Each exercise's time, for the muscle map.
        let timed = ExerciseResult.timed(recorder.completed, timeline: timeline)
        if !timed.isEmpty { record.exercises = timed }
        WorkoutLog.shared.upsert(record)
        finished = record
    }

    /// Logs before dismissing, so the Library's summary sheet has the record when the player is gone.
    private func close() {
        logWorkout()
        dismiss()
    }

    private func handle(_ command: WatchCommand) {
        switch command {
        case .alwaysSkip: alwaysSkipNow()
        case .end: close()
        default: clock.apply(command, timeline: timeline, skipping: skipped)
        }
    }

    /// Marks the current (or, in a rest, the coming) exercise and moves past it.
    private func alwaysSkipNow() {
        guard let n = timeline.exerciseToMark(at: clock.time) else { return }
        skips.add(n, videoID: timeline.videoID)
        if let target = timeline.autoSkipTarget(at: clock.time, skipping: skipped) { clock.seek(to: target) }
    }

    private var topBar: some View {
        HStack {
            Button { close() } label: {
                Image(systemName: "xmark").font(.system(size: 15, weight: .bold))
                    .frame(width: 40, height: 40).background(Theme.surface, in: Circle())
            }
            .accessibilityLabel("Close")
            Spacer()
            Text(timeline.title)
                .font(.system(size: 15, weight: .semibold)).lineLimit(1)
            Spacer()
            Text(clock.mode == .timerOnly ? "Timer" : "Video")
                .font(.system(size: 13)).foregroundStyle(Theme.muted)
                .frame(width: 40)
        }
        .padding(.horizontal, 16).padding(.bottom, 10)
    }

    @ViewBuilder private var video: some View {
        if clock.mode == .timerOnly {
            VStack(spacing: 6) {
                Image(systemName: "timer").font(.system(size: 30))
                Text("Video unavailable, running as a timer").font(.footnote)
            }
            .foregroundStyle(Theme.muted)
            .frame(maxWidth: .infinity).frame(height: 120).background(Theme.surface)
        } else {
            YouTubePlayerView(videoID: timeline.videoID, clock: clock).aspectRatio(16 / 9, contentMode: .fit)
        }
    }

    /// Tall enough to keep two lines for the exercise name (every iPhone but the SE-sized ones).
    private static let roomyScreen = UIScreen.main.bounds.height >= 800

    private func current(_ pos: TimelinePosition) -> some View {
        let isRest = pos.segment?.kind == .rest || pos.phase == .intro
        let color = isRest ? Theme.rest : Theme.work
        let label: String = {
            switch pos.phase {
            case .intro: return "GET READY"
            case .finished: return "DONE"
            case .segment: return isRest ? "REST" : "EXERCISE \(pos.segment!.exerciseNumber) OF \(pos.exerciseCount)"
            }
        }()
        let name = isRest ? "Next: \(pos.next?.name ?? "")" : (pos.segment?.name ?? timeline.title)
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(label).foregroundStyle(color)
                Spacer()
                Text("\(clock.time.clockString) / \(timeline.videoLength.clockString)")
                    .monospacedDigit().foregroundStyle(Theme.muted)
            }
            .font(.system(size: 14, weight: .semibold))
            // Each on its own row, so nothing of any length shares a row with the countdown: the
            // countdown and the weight (both a fixed size) on top, the name below at full width.
            HStack(alignment: .center, spacing: 12) {
                Text(pos.remaining.clockString)
                    .font(.system(size: 64, weight: .bold, design: .rounded)).monospacedDigit()
                    .foregroundStyle(color)
                    .lineLimit(1).fixedSize()
                Spacer(minLength: 0)
                // The dumbbells for this exercise, or in a rest for the next one.
                if let kg = (isRest ? pos.next : pos.segment).flatMap({ weights[$0.exerciseNumber] }) {
                    WeightChip(kg: kg, large: true)
                }
            }
            // Two lines' room on a tall screen, so a long name doesn't move what's below; a small
            // one (iPhone SE) can't spare the height, so there a short name takes one line.
            Text(name).font(.system(size: 26, weight: .bold))
                .lineLimit(2, reservesSpace: Self.roomyScreen).minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, alignment: .leading)
            if !isRest, pos.phase == .segment, let next = pos.next {
                (Text("Next: \(next.name)") + Text(weights[next.exerciseNumber].map { " · " + DumbbellWeight.text($0) } ?? "")
                    .foregroundColor(.white))
                    .font(.system(size: 15)).foregroundStyle(Theme.muted).lineLimit(1)
            }
            if let n = timeline.exerciseToMark(at: clock.time),
               let exercise = timeline.segments.first(where: { $0.kind == .work && $0.exerciseNumber == n }) {
                Button { alwaysSkipNow() } label: {
                    Label("Always skip \(exercise.name)", systemImage: "eye.slash")
                        .font(.system(size: 13, weight: .semibold)).lineLimit(1)
                }
                .foregroundStyle(Theme.muted)
            }
        }
    }

    /// Heart rate and calories come from the watch's workout session ("--" without a watch).
    private var stats: some View {
        HStack(spacing: 10) {
            StatTile(label: "Heart", value: metrics?.heartRateText ?? "--", color: Theme.heart)
            StatTile(label: "Active kcal", value: metrics?.activeEnergyText ?? "--", color: Theme.energy)
            StatTile(label: "Elapsed", value: max(0, clock.time - timeline.firstExerciseStart).clockString, color: .white)
        }
    }

    private func upNext(_ pos: TimelinePosition) -> some View {
        let upcoming = timeline.segments
            .filter { $0.kind == .work && $0.start > clock.time && !skipped.contains($0.exerciseNumber) }
            .prefix(3)
        return VStack(alignment: .leading, spacing: 8) {
            Text("UP NEXT").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.muted)
            ForEach(Array(upcoming), id: \.start) { seg in
                HStack {
                    Text(seg.name)
                    Spacer()
                    if let kg = weights[seg.exerciseNumber] {
                        Text(DumbbellWeight.text(kg)).monospacedDigit()
                    }
                    Text("\(Int(seg.duration)) s").foregroundStyle(Theme.muted).monospacedDigit()
                }
                .font(.system(size: 16))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func controls(_ pos: TimelinePosition) -> some View {
        HStack(spacing: 10) {
            ControlButton(title: "Back", filled: false) { clock.apply(.back, timeline: timeline, skipping: skipped) }
            ControlButton(title: clock.isPlaying ? "Pause" : "Play", filled: false) { clock.togglePlay() }
            ControlButton(title: "Skip", filled: true) { clock.apply(.skip, timeline: timeline, skipping: skipped) }
                .disabled(timeline.skipTarget(from: clock.time, skipping: skipped) == nil)
        }
    }
}

/// "6 kg" on lime: the dumbbells for an exercise.
struct WeightChip: View {
    let kg: Double
    /// Beside the player's countdown.
    var large = false
    var body: some View {
        Text(DumbbellWeight.text(kg))
            .font(.system(size: large ? 22 : 17, weight: .bold)).monospacedDigit()
            .lineLimit(1).fixedSize()
            .foregroundStyle(Theme.background)
            .padding(.horizontal, large ? 10 : 8).padding(.vertical, large ? 5 : 4)
            .background(Theme.work, in: RoundedRectangle(cornerRadius: large ? 10 : 8))
            .accessibilityLabel("Dumbbells \(DumbbellWeight.text(kg))")
    }
}

private struct StatTile: View {
    let label: String, value: String, color: Color
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.system(size: 12)).foregroundStyle(Theme.muted)
            Text(value).font(.system(size: 24, weight: .bold, design: .rounded)).monospacedDigit().foregroundStyle(color)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16))
    }
}

private struct ControlButton: View {
    let title: String, filled: Bool, action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(title).font(.system(size: 16, weight: filled ? .bold : .semibold))
                .frame(maxWidth: .infinity).frame(height: 54)
                .foregroundStyle(filled ? Theme.background : .white)
                .background(filled ? Theme.work : Theme.surface, in: Capsule())
        }
    }
}

/// One thin bar per exercise; done = lime, current = dim lime, upcoming = grey, always-skipped = faint.
private struct SegmentStrip: View {
    let timeline: WorkoutTimeline
    let time: Double
    let skipped: Set<Int>
    var body: some View {
        let works = timeline.segments.filter { $0.kind == .work }
        HStack(spacing: 2) {
            ForEach(works, id: \.start) { seg in
                Capsule()
                    .fill(skipped.contains(seg.exerciseNumber) ? Theme.track.opacity(0.35)
                          : seg.end <= time ? Theme.work : (seg.start <= time ? Theme.work.opacity(0.45) : Theme.track))
                    .frame(height: 5)
            }
        }
    }
}
