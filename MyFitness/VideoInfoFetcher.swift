import Foundation

/// The free first look at a video: its title (oEmbed) and its length and description (the watch page).
struct VideoInfo {
    var title: String
    var length: Double
    var description: String
}

enum VideoInfoFetcher {
    static func fetch(_ videoID: String) async -> VideoInfo {
        async let oembedTitle = title(videoID)
        async let page = watchPage(videoID)
        let p = await page
        let t = await oembedTitle
        return VideoInfo(title: t ?? p?.title ?? "Video workout",
                         length: p?.lengthSeconds ?? 0,
                         description: p?.description ?? "")
    }

    private static func title(_ id: String) async -> String? {
        var c = URLComponents(string: "https://www.youtube.com/oembed")!
        c.queryItems = [URLQueryItem(name: "url", value: VideoLink.watchURL(id).absoluteString),
                        URLQueryItem(name: "format", value: "json")]
        guard let url = c.url, let (data, _) = try? await URLSession.shared.data(from: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return json["title"] as? String
    }

    private static func watchPage(_ id: String) async -> VideoPage? {
        var req = URLRequest(url: VideoLink.watchURL(id))
        req.setValue("en-US,en;q=0.9", forHTTPHeaderField: "Accept-Language")
        guard let (data, _) = try? await URLSession.shared.data(for: req),
              let html = String(data: data, encoding: .utf8) else { return nil }
        return VideoPage(html: html)
    }
}
