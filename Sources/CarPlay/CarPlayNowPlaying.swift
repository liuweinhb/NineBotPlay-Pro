import Foundation

/// Now Playing updates include independent groups for track metadata and playback.
/// Wire fields cross-checked against iap2-rs and Redline Digital Dash.
struct CarPlayNowPlaying: Equatable {
    static let startID: UInt16 = 0x5000
    static let updateID: UInt16 = 0x5001
    static let stopID: UInt16 = 0x5002

    var title = ""
    var artist = ""
    var album = ""
    var app = ""
    var duration: Double = 0
    var elapsed: Double = 0
    var playing = false

    var trackIdentity: String {
        [trackID?.base64EncodedString() ?? "", title, artist, album].joined(separator: "\u{1f}")
    }

    private var trackID: Data?
    private var sampledAt: TimeInterval = 0

    static func subscription() throws -> IAP2Message {
        func group(_ id: UInt16, fields: [UInt16]) throws -> IAP2Parameter {
            var data = Data()
            for field in fields { data.append(try IAP2Parameter(id: field, value: Data()).encoded()) }
            return IAP2Parameter(id: id, value: data)
        }
        return try IAP2Message(id: startID, parameters: [
            group(0, fields: [0, 1, 4, 12, 26]),
            group(1, fields: [0, 1, 7])
        ])
    }

    func position(at now: TimeInterval) -> Double {
        let time = elapsed + (playing ? max(0, now - sampledAt) : 0)
        return duration > 0 ? min(time, duration) : time
    }

    mutating func apply(_ message: IAP2Message, now: TimeInterval) throws {
        guard message.id == Self.updateID else { return }
        var updated = self
        updated.elapsed = position(at: now)
        updated.sampledAt = now
        if let track = message.parameters.first(where: { $0.id == 0 }) {
            updated.updateTrack(try IAP2Parameter.parse(track.value))
        }
        if let playback = message.parameters.first(where: { $0.id == 1 }) {
            updated.updatePlayback(try IAP2Parameter.parse(playback.value))
        }
        // Track and playback groups can arrive together or as independent updates.
        self = updated
    }

    private mutating func updateTrack(_ fields: [IAP2Parameter]) {
        let id = fields.first { $0.id == 0 }?.value
        let newTitle = fields.first { $0.id == 1 }.map { Self.text($0.value) }
        let newID = id.map { !$0.isEmpty && $0 != trackID } ?? false
        let changed = newID || (newTitle.map { $0 != title } ?? false)
        if changed || newTitle == "" {
            title = ""; artist = ""; album = ""; elapsed = 0; duration = 0
        }
        if let id, !id.isEmpty { trackID = id }
        if let newTitle { title = newTitle }
        for field in fields {
            switch field.id {
            case 4 where field.value.count == 4: duration = Double(field.value.be32(0)) / 1000
            case 12: artist = Self.text(field.value)
            case 26: album = Self.text(field.value)
            default: break
            }
        }
    }

    private mutating func updatePlayback(_ fields: [IAP2Parameter]) {
        for field in fields {
            switch field.id {
            case 0:
                if let status = field.value.first { playing = status == 1 }
            case 1 where field.value.count == 4: elapsed = Double(field.value.be32(0)) / 1000
            case 7: app = Self.text(field.value)
            default: break
            }
        }
    }

    private static func text(_ value: Data) -> String {
        String(decoding: value.prefix(400).prefix { $0 != 0 }, as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
