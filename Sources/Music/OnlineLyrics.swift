import Foundation

enum OnlineLyrics {
    struct Track: Hashable {
        let title: String
        let artist: String
        let album: String
        let duration: Int
    }

    private struct Result: Decodable {
        let trackName: String
        let artistName: String
        let duration: Double
        let syncedLyrics: String?
    }

    static func fetch(_ track: Track) async -> LyricTimeline? {
        guard !track.title.isEmpty, !track.artist.isEmpty, track.duration > 0 else { return nil }
        var url = URLComponents()
        url.scheme = "https"
        url.host = "lrclib.net"
        url.path = "/api/get"
        url.queryItems = [
            .init(name: "track_name", value: track.title),
            .init(name: "artist_name", value: track.artist),
            .init(name: "album_name", value: track.album),
            .init(name: "duration", value: String(track.duration))
        ]
        guard let endpoint = url.url else { return nil }
        var request = URLRequest(url: endpoint, timeoutInterval: 8)
        request.setValue("NineBotPlay Pro (https://github.com/realjuemie/NineBotPlay-Pro)", forHTTPHeaderField: "User-Agent")
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        let session = URLSession(configuration: configuration)
        defer { session.finishTasksAndInvalidate() }
        guard let (data, response) = try? await session.data(for: request),
              let response = response as? HTTPURLResponse, response.statusCode == 200,
              data.count <= 512 * 1024,
              let result = try? JSONDecoder().decode(Result.self, from: data),
              matches(result.trackName, track.title), matches(result.artistName, track.artist),
              abs(result.duration - Double(track.duration)) <= 2,
              let lyrics = result.syncedLyrics else { return nil }
        return try? LyricTimeline.validated(lyrics)
    }

    private static func matches(_ a: String, _ b: String) -> Bool {
        a.trimmingCharacters(in: .whitespacesAndNewlines)
            .compare(b.trimmingCharacters(in: .whitespacesAndNewlines), options: [.caseInsensitive, .widthInsensitive]) == .orderedSame
    }
}
