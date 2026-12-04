import OSLog
import SwiftUI
import WebKit

private let log = Logger(subsystem: "com.abhicodes.myfitness", category: "youtube")

/// Sends the clock's play/pause/seek commands into the YouTube IFrame player.
final class YouTubeWebPlayer: VideoPlayerCommands {
    weak var webView: WKWebView?

    func play() { js("player.playVideo()") }
    func pause() { js("player.pauseVideo()") }
    func seek(to time: Double) { js("player.seekTo(\(time), true)") }

    private func js(_ code: String) {
        webView?.evaluateJavaScript(code, completionHandler: nil)
    }
}

/// Plays a YouTube video through the IFrame Player API and forwards its events to `PlaybackClock`.
/// All the rules (queued seeks, stale time reports, timer fallback) live in the clock.
struct YouTubePlayerView: UIViewRepresentable {
    let videoID: String
    let clock: PlaybackClock

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.userContentController.add(MessageProxy(clock: clock), name: "yt")

        let web = WKWebView(frame: .zero, configuration: config)
        web.isOpaque = false
        web.backgroundColor = .black
        web.scrollView.isScrollEnabled = false

        let player = YouTubeWebPlayer()
        player.webView = web
        clock.player = player

        guard WorkoutTimeline.isValidVideoID(videoID) else {
            // Not during the view update: publishing from inside makeUIView is undefined in SwiftUI.
            Task { @MainActor [clock] in clock.videoFailed() }
            return web
        }
        web.loadHTMLString(Self.html(videoID: videoID), baseURL: Self.embedOrigin)
        return web
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    static func dismantleUIView(_ uiView: WKWebView, coordinator: ()) {
        uiView.configuration.userContentController.removeScriptMessageHandler(forName: "yt")
    }

    /// Avoids a retain cycle between WKUserContentController and the clock.
    private final class MessageProxy: NSObject, WKScriptMessageHandler {
        weak var clock: PlaybackClock?
        init(clock: PlaybackClock) { self.clock = clock }

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let body = message.body as? [String: Any] else { return }
            Task { @MainActor in
                guard let clock = self.clock else { return }
                switch body["event"] as? String {
                case "ready":
                    log.info("YouTube player ready")
                    clock.videoReady()
                case "time": if let t = (body["time"] as? NSNumber)?.doubleValue { clock.videoTime(t) }
                case "state": if let s = (body["state"] as? NSNumber)?.intValue { clock.videoState(s) }
                case "error":
                    log.error("YouTube player error \(String(describing: body["code"]), privacy: .public)")
                    clock.videoFailed()
                default: break
                }
            }
        }
    }

    /// The page's own origin, sent to YouTube as the embedder. YouTube rejects embeds that claim to be
    /// youtube.com (error 152); apps identify themselves with their bundle ID as an https origin.
    static let embedOrigin = URL(string: "https://\(Bundle.main.bundleIdentifier ?? "com.abhicodes.myfitness")")!

    /// `videoID` must already have passed `WorkoutTimeline.isValidVideoID`.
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
            playerVars: { playsinline: 1, rel: 0, modestbranding: 1, origin: '\(embedOrigin.absoluteString)' },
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
