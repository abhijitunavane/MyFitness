import SwiftUI
import WebKit

/// Plays a YouTube video through the IFrame Player API and publishes its current time.
/// The video's own time drives the workout, so ads and pauses can't push the timeline out of step.
/// If the video can't load within `loadTimeout`, it switches to timer-only mode and keeps the clock itself.
@MainActor
final class WorkoutClock: ObservableObject {
    enum Mode: Equatable { case loading, video, timerOnly }

    @Published private(set) var time: Double = 0
    @Published private(set) var isPlaying = false
    @Published private(set) var mode: Mode = .loading

    let videoID: String
    private let loadTimeout: TimeInterval
    weak var webView: WKWebView?
    private var timer: Timer?
    private var lastTick = Date()

    init(videoID: String, loadTimeout: TimeInterval = 12) {
        self.videoID = videoID
        self.loadTimeout = loadTimeout
        DispatchQueue.main.asyncAfter(deadline: .now() + loadTimeout) { [weak self] in
            guard let self, self.mode == .loading else { return }
            self.fallBackToTimer()
        }
    }

    // MARK: Controls

    func play() {
        switch mode {
        case .video: js("player.playVideo()")
        case .timerOnly: isPlaying = true; lastTick = Date()
        case .loading: break
        }
    }

    func pause() {
        switch mode {
        case .video: js("player.pauseVideo()")
        case .timerOnly: isPlaying = false
        case .loading: break
        }
    }

    func togglePlay() { isPlaying ? pause() : play() }

    func seek(to t: Double) {
        let target = max(0, t)
        time = target
        if mode == .video { js("player.seekTo(\(target), true)") }
    }

    func fallBackToTimer() {
        mode = .timerOnly
        webView?.isHidden = true
        timer?.invalidate()
        lastTick = Date()
        timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        isPlaying = true
    }

    private func tick() {
        let now = Date()
        if isPlaying { time += now.timeIntervalSince(lastTick) }
        lastTick = now
    }

    // MARK: Messages from the page

    fileprivate func handle(_ body: [String: Any]) {
        switch body["event"] as? String {
        case "ready":
            mode = .video
            js("player.playVideo()")
        case "time":
            if let t = body["time"] as? Double, mode == .video { time = t }
        case "state":
            // 1 = playing, 2 = paused, 0 = ended, 3 = buffering
            if let s = body["state"] as? Int { isPlaying = (s == 1 || s == 3) }
        case "error":
            if mode != .timerOnly { fallBackToTimer() }
        default: break
        }
    }

    private func js(_ code: String) {
        webView?.evaluateJavaScript(code, completionHandler: nil)
    }

    deinit { timer?.invalidate() }
}

struct YouTubePlayerView: UIViewRepresentable {
    @ObservedObject var clock: WorkoutClock

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.userContentController.add(MessageProxy(clock: clock), name: "yt")

        let web = WKWebView(frame: .zero, configuration: config)
        web.isOpaque = false
        web.backgroundColor = .black
        web.scrollView.isScrollEnabled = false
        clock.webView = web
        web.loadHTMLString(Self.html(videoID: clock.videoID), baseURL: URL(string: "https://www.youtube.com"))
        return web
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    static func dismantleUIView(_ uiView: WKWebView, coordinator: ()) {
        uiView.configuration.userContentController.removeScriptMessageHandler(forName: "yt")
    }

    /// Avoids a retain cycle between WKUserContentController and the clock.
    private final class MessageProxy: NSObject, WKScriptMessageHandler {
        weak var clock: WorkoutClock?
        init(clock: WorkoutClock) { self.clock = clock }
        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let body = message.body as? [String: Any] else { return }
            Task { @MainActor in self.clock?.handle(body) }
        }
    }

    static func html(videoID: String) -> String {
        """
        <!doctype html><html><head>
        <meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1">
        <style>html,body{margin:0;height:100%;background:#000}#p{width:100%;height:100%}</style>
        </head><body><div id="p"></div>
        <script src="https://www.youtube.com/iframe_api"></script>
        <script>
        var player;
        function post(m){ window.webkit.messageHandlers.yt.postMessage(m); }
        function onYouTubeIframeAPIReady(){
          player = new YT.Player('p', {
            videoId: '\(videoID)',
            playerVars: { playsinline: 1, rel: 0, modestbranding: 1, origin: 'https://www.youtube.com' },
            events: {
              onReady: function(){ post({event:'ready'});
                setInterval(function(){ post({event:'time', time: player.getCurrentTime()}); }, 250); },
              onStateChange: function(e){ post({event:'state', state: e.data}); },
              onError: function(e){ post({event:'error', code: e.data}); }
            }
          });
        }
        </script></body></html>
        """
    }
}
