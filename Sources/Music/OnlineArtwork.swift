import Foundation

enum OnlineArtwork {
    struct Track: Equatable {
        let title: String
        let artist: String
        let album: String
        let seconds: Int
    }

    private struct SearchResult: Decodable {
        let count: Int
        let recordings: [Recording]
    }

    private struct Recording: Decodable {
        let title: String
        let length: Int?
        let credits: [Credit]?
        let releases: [Release]?

        enum CodingKeys: String, CodingKey {
            case title, length, releases
            case credits = "artist-credit"
        }
    }

    private struct Credit: Decodable {
        let name: String
        let joinphrase: String?
    }

    private struct Release: Decodable {
        let title: String
        let date: String?
        let group: Group?

        enum CodingKeys: String, CodingKey {
            case title, date
            case group = "release-group"
        }
    }

    private struct Group: Decodable {
        let id: UUID
        let title: String
        let type: String?
        let secondaryTypes: [String]?

        enum CodingKeys: String, CodingKey {
            case id, title
            case type = "primary-type"
            case secondaryTypes = "secondary-types"
        }
    }

    static func fetch(_ track: Track) async throws -> Data? {
        guard !track.title.isEmpty, !track.artist.isEmpty || !track.album.isEmpty || track.seconds > 0 else { return nil }
        var terms = ["recording:\(quoted(track.title))"]
        if !track.artist.isEmpty { terms.append("artist:\(quoted(track.artist))") }
        if !track.album.isEmpty { terms.append("release:\(quoted(track.album))") }
        var endpoint = URLComponents(string: "https://musicbrainz.org/ws/2/recording/")!
        endpoint.queryItems = [
            URLQueryItem(name: "query", value: terms.joined(separator: " AND ")),
            URLQueryItem(name: "limit", value: "25"),
            URLQueryItem(name: "fmt", value: "json")
        ]
        guard let url = endpoint.url, let data = try await download(url) else { return nil }
        let result = try JSONDecoder().decode(SearchResult.self, from: data)
        let title = normalized(track.title), artist = normalized(track.artist), album = normalized(track.album)
        let recordings = result.recordings.filter { recording in
            guard normalized(recording.title) == title else { return false }
            if !artist.isEmpty {
                let names = recording.credits ?? []
                let fullCredit = names.map { $0.name + ($0.joinphrase ?? "") }.joined()
                guard normalized(fullCredit) == artist || names.contains(where: { normalized($0.name) == artist }) else { return false }
            }
            if let length = recording.length, track.seconds > 0 {
                return abs(Double(length) / 1_000 - Double(track.seconds)) <= 5
            }
            return !artist.isEmpty || !album.isEmpty
        }
        let releases = recordings.flatMap { $0.releases ?? [] }
        let groupID: UUID?
        if !album.isEmpty {
            let matches = releases.filter { normalized($0.title) == album || normalized($0.group?.title ?? "") == album }
            let groups = Set(matches.compactMap { $0.group?.id })
            groupID = groups.count == 1 ? groups.first : nil
        } else {
            guard result.count <= 25, recordings.count == 1 else { return nil }
            let dated = releases.filter {
                guard let group = $0.group, $0.date != nil else { return false }
                return (group.type == "Album" || group.type == "Single" || group.type == "EP") &&
                    (group.secondaryTypes ?? []).isEmpty
            }
            let earliest = dated.compactMap(\.date).min()
            let groups = Set(dated.filter { $0.date == earliest }.compactMap { $0.group?.id })
            groupID = groups.count == 1 ? groups.first : nil
        }
        guard let groupID else { return nil }
        let group = groupID.uuidString.lowercased()
        let art = URL(string: "https://coverartarchive.org/release-group/\(group)/front-250")!
        return try await download(art)
    }

    private static func download(_ url: URL) async throws -> Data? {
        var request = URLRequest(url: url, timeoutInterval: 10)
        request.setValue("NineBotPlayPro/\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1") (https://github.com/realjuemie/NineBotPlay-Pro)",
                         forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        if http.statusCode == 404 { return nil }
        guard http.statusCode == 200, data.count <= 2 * 1_024 * 1_024 else { throw URLError(.badServerResponse) }
        return data
    }

    private static func quoted(_ text: String) -> String {
        let escaped = text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        return "\"\(escaped)\""
    }

    private static func normalized(_ text: String) -> String {
        let simplified = text.applyingTransform(.init(rawValue: "Traditional-Simplified"), reverse: false) ?? text
        return simplified.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    }
}
