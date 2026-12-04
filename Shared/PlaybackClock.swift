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

    @Published private(set) var time: Double = 0
    /// While loading, this is what the user wants (play or pause), applied once the video is ready.
    @Published private(set) var isPlaying = true
    @Published private(set) var mode: Mode = .loading

    var player: VideoPlayerCommands?

    private var pendingSeek: Double?       // a seek requested before the video was ready
    private var seekTarget: Double?        // a seek sent to the video that hasn't shown up in its time yet
    private var ignoredReports = 0
    private var lastTick: Date?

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

    func videoTime(_ t: Double) {
        guard mode == .video else { return }
        if let target = seekTarget {
            if abs(t - target) > Self.seekTolerance, ignoredReports < Self.maxIgnoredReports {
                ignoredReports += 1
                return
            }
            seekTarget = nil
        }
        time = t
    }

    /// YouTube player states: 1 playing, 3 buffering, 2 paused, 0 ended.
    func videoState(_ state: Int) {
        guard mode == .video else { return }
        isPlaying = (state == 1 || state == 3)
    }

    func videoFailed(now: Date = Date()) {
        guard mode != .timerOnly else { return }
        startTimer(now: now)
    }

    func loadTimedOut(now: Date = Date()) {
        guard mode == .loading else { return }
        startTimer(now: now)
    }

    // MARK: Timer-only mode

    func tick(now: Date = Date()) {
        guard mode == .timerOnly else { return }
        if isPlaying, let last = lastTick { time += now.timeIntervalSince(last) }
        lastTick = now
    }

    private func startTimer(now: Date) {
        mode = .timerOnly
        pendingSeek = nil
        seekTarget = nil
        lastTick = now
    }

    private func sendSeek(_ t: Double) {
        seekTarget = t
        ignoredReports = 0
        player?.seek(to: t)
    }
}
