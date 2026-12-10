import Combine
import Foundation

/// What the clock can ask a video player to do. The iPhone's YouTube web view implements it;
/// tests use a fake.
protocol VideoPlayerCommands: AnyObject {
    func play()
    func pause()
    func seek(to time: Double)
}

/// The workout's clock. While the video plays, the video's own time drives it (so ads and pauses
/// can't knock it out of step). If the video can't load, or fails mid-workout, it counts by itself.
///
/// The video reports its time only every 0.25 s, so between reports the clock counts on by
/// itself (see `tick(now:)`); otherwise the countdown would trail the video by up to a report.
///
/// It holds no timers: the owner calls `tick(now:)` regularly and `loadTimedOut(now:)` once,
/// which keeps every rule here testable.
@MainActor
final class PlaybackClock: ObservableObject {
    enum Mode: Equatable { case loading, video, timerOnly }

    /// After a seek, polls that still report the old position are ignored, but only this many,
    /// in case the video really did land somewhere else.
    static let maxIgnoredReports = 8
    /// A reported time this close to a seek target counts as the seek having landed.
    static let seekTolerance = 1.5
    /// How far past the last report the clock may count on its own, in case reports stop.
    static let maxExtrapolation = 1.0
    /// A report this little behind the counted-on time is just timing noise, not a jump back.
    static let backwardJitter = 0.3

    @Published private(set) var time: Double = 0
    /// While loading, this is what the user wants (play or pause), applied once the video is ready.
    @Published private(set) var isPlaying = true
    @Published private(set) var mode: Mode = .loading

    var player: VideoPlayerCommands?

    private var pendingSeek: Double?       // a seek requested before the video was ready
    private var seekTarget: Double?        // a seek sent to the video that hasn't shown up in its time yet
    private var ignoredReports = 0
    private var lastTick: Date?
    private var lastReport: (time: Double, at: Date)?
    /// True only in YouTube's "playing" state: paused and buffering videos don't advance.
    private var videoAdvancing = false

    init() {}

    // MARK: User controls

    func play(now: Date = Date()) {
        switch mode {
        case .loading: isPlaying = true
        case .video: player?.play()
        case .timerOnly: tick(now: now); isPlaying = true
        }
    }

    func pause(now: Date = Date()) {
        switch mode {
        case .loading: isPlaying = false
        case .video: player?.pause()
        case .timerOnly: tick(now: now); isPlaying = false
        }
    }

    func togglePlay() { isPlaying ? pause() : play() }

    /// The app went to the background, where it's suspended. The video pauses there by itself;
    /// the timer has to be paused here, or it would jump ahead by the time away on return.
    func enteredBackground(now: Date = Date()) {
        if mode == .timerOnly { pause(now: now) }
    }

    func seek(to target: Double) {
        let t = max(0, target)
        time = t
        switch mode {
        case .loading: pendingSeek = t
        case .video: sendSeek(t)
        case .timerOnly: break
        }
    }

    // MARK: Events from the video player

    func videoReady() {
        guard mode == .loading else { return }
        mode = .video
        if let t = pendingSeek { sendSeek(t); pendingSeek = nil }
        if isPlaying { player?.play() }
    }

    func videoTime(_ t: Double, now: Date = Date()) {
        guard mode == .video else { return }
        if let target = seekTarget {
            if abs(t - target) > Self.seekTolerance, ignoredReports < Self.maxIgnoredReports {
                ignoredReports += 1
                return
            }
            seekTarget = nil
        }
        lastReport = (t, now)
        let jitter = videoAdvancing && t < time && time - t < Self.backwardJitter
        if !jitter { time = t }
    }

    /// YouTube player states: 1 playing, 3 buffering, 2 paused, 0 ended.
    func videoState(_ state: Int) {
        guard mode == .video else { return }
        isPlaying = (state == 1 || state == 3)
        videoAdvancing = state == 1
    }

    func videoFailed(now: Date = Date()) {
        guard mode != .timerOnly else { return }
        startTimer(now: now)
    }

    func loadTimedOut(now: Date = Date()) {
        guard mode == .loading else { return }
        startTimer(now: now)
    }

    // MARK: Ticks (counting between video reports, and timer-only mode)

    func tick(now: Date = Date()) {
        switch mode {
        case .loading:
            break
        case .video:
            // Count on from the last report, but not past a seek that hasn't landed yet.
            guard videoAdvancing, seekTarget == nil, let report = lastReport else { return }
            let elapsed = min(max(0, now.timeIntervalSince(report.at)), Self.maxExtrapolation)
            time = max(time, report.time + elapsed)
        case .timerOnly:
            if isPlaying, let last = lastTick { time += now.timeIntervalSince(last) }
            lastTick = now
        }
    }

    private func startTimer(now: Date) {
        mode = .timerOnly
        pendingSeek = nil
        seekTarget = nil
        lastTick = now
    }

    private func sendSeek(_ t: Double) {
        seekTarget = t
        lastReport = nil
        ignoredReports = 0
        player?.seek(to: t)
    }
}
