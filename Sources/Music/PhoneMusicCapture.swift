import Combine
import MediaPlayer
import UIKit

enum MusicCaptureSource: String, CaseIterable, Identifiable {
    case local = "本地音频"
    case appleMusic = "Apple Music"
    case carPlay = "CarPlay 正在播放"
    case systemAudio = "系统音频听写"

    var id: Self { self }
}

@MainActor final class PhoneMusicCapture: ObservableObject {
    @Published var source: MusicCaptureSource {
        didSet {
            UserDefaults.standard.set(source.rawValue, forKey: "music.captureSource")
            manualLyrics = nil
            appleTrack = nil
            snapshot = MusicSnapshot()
            updateAuthorizationIfNeeded()
            refresh()
        }
    }
    @Published private(set) var snapshot = MusicSnapshot()
    @Published private(set) var lyricsStatus = ""
    @Published private(set) var lyricsImportError = ""
    @Published private(set) var authorization: MPMediaLibraryAuthorizationStatus = .notDetermined
    @Published var usesOnlineLyrics = UserDefaults.standard.bool(forKey: "music.onlineLyrics") {
        didSet {
            UserDefaults.standard.set(usesOnlineLyrics, forKey: "music.onlineLyrics")
            refresh()
        }
    }

    private var timer: Timer?
    private var selected = false
    private var accessory: CarPlayNowPlaying?
    private var appleTrack: AppleTrack?
    private var manualLyrics: (track: String, timeline: LyricTimeline)?
    private var lyricTask: Task<Void, Never>?
    private var lyricQuery: OnlineLyrics.Track?
    private var onlineLyrics: LyricTimeline?

    private struct AppleTrack {
        let key: String
        let cover: UIImage?
        let lyrics: LyricTimeline?
        let staticLyrics: String
    }

    init() {
        source = MusicCaptureSource(rawValue: UserDefaults.standard.string(forKey: "music.captureSource") ?? "") ?? .local
    }

    deinit { timer?.invalidate(); lyricTask?.cancel() }

    func observeWhileSelected(_ selected: Bool) {
        self.selected = selected
        updateAuthorizationIfNeeded()
        refresh()
    }

    private func updateAuthorizationIfNeeded() {
        if selected && source == .appleMusic { authorization = MPMediaLibrary.authorizationStatus() }
    }

    func requestAppleMusicAccess() async {
        authorization = await withCheckedContinuation { continuation in
            MPMediaLibrary.requestAuthorization { continuation.resume(returning: $0) }
        }
        refresh()
    }

    func receiveAccessoryMusic(_ update: CarPlayNowPlaying?) {
        accessory = update
        if selected && source == .carPlay { refresh() }
    }

    func importLyrics(_ url: URL) {
        let key = snapshot.trackIdentity
        guard snapshot.hasTrack else { return }
        do {
            let timeline = try LyricTimeline.read(from: url)
            manualLyrics = (key, timeline)
            lyricsImportError = ""
            refresh()
        } catch { lyricsImportError = error.localizedDescription }
    }

    private func refresh() {
        let observing = selected && (source == .appleMusic || source == .carPlay)
        if observing && timer == nil {
            let newTimer = Timer(timeInterval: 0.30, repeats: true) { [weak self] _ in
                Task { @MainActor in self?.refresh() }
            }
            RunLoop.main.add(newTimer, forMode: .common)
            timer = newTimer
        } else if !observing {
            timer?.invalidate()
            timer = nil
        }
        guard observing else { setLyricQuery(nil); return }

        let now = ProcessInfo.processInfo.systemUptime
        let time: Double
        var next: MusicSnapshot
        var nativeLyrics: LyricTimeline?
        var plainLyrics = ""
        var album = ""
        switch source {
        case .local, .systemAudio: return
        case .appleMusic:
            guard authorization == .authorized else { publish(MusicSnapshot()); return }
            let player = MPMusicPlayerController.systemMusicPlayer
            guard let item = player.nowPlayingItem, let title = item.title, !title.isEmpty else {
                appleTrack = nil
                publish(MusicSnapshot())
                return
            }
            let key = [String(item.persistentID), item.playbackStoreID, title, item.artist ?? "", item.albumTitle ?? ""]
                .joined(separator: "\u{1f}")
            if appleTrack?.key != key {
                let lyrics = String((item.lyrics ?? "").prefix(32_768))
                let timeline = LyricTimeline(lyrics)
                let plain = timeline.cues.isEmpty
                    ? lyrics.split(whereSeparator: \.isNewline).prefix(2).joined(separator: "\n")
                    : ""
                appleTrack = AppleTrack(key: key, cover: item.artwork?.image(at: CGSize(width: 256, height: 256)),
                                        lyrics: timeline.cues.isEmpty ? nil : timeline, staticLyrics: String(plain.prefix(72)))
            }
            nativeLyrics = appleTrack?.lyrics
            plainLyrics = appleTrack?.staticLyrics ?? ""
            album = item.albumTitle ?? ""
            next = MusicSnapshot(title: title, artist: item.artist ?? "", cover: appleTrack?.cover,
                                 origin: item.albumTitle ?? "Apple Music", externalID: key,
                                 duration: seconds(item.playbackDuration), playing: player.playbackState == .playing)
            time = player.currentPlaybackTime
        case .carPlay:
            guard let accessory, !accessory.title.isEmpty else { publish(MusicSnapshot()); return }
            album = accessory.album
            next = MusicSnapshot(title: accessory.title, artist: accessory.artist,
                                 origin: accessory.app.isEmpty ? accessory.album : accessory.app,
                                 externalID: accessory.trackIdentity,
                                 duration: seconds(accessory.duration), playing: accessory.playing)
            time = accessory.position(at: now)
        }
        if snapshot.trackIdentity != next.trackIdentity { lyricsImportError = "" }
        if manualLyrics?.track != next.trackIdentity { manualLyrics = nil }
        if usesOnlineLyrics, manualLyrics == nil, nativeLyrics == nil, !next.artist.isEmpty, next.duration > 0 {
            setLyricQuery(.init(title: next.title, artist: next.artist, album: album, duration: next.duration))
        } else {
            setLyricQuery(nil)
        }
        let timeline = manualLyrics?.timeline ?? nativeLyrics ?? onlineLyrics
        let validTime = time.isFinite ? max(0, time) : 0
        next.second = seconds(validTime)
        if let timeline {
            let lyrics = timeline.lyrics(at: validTime)
            next.current = lyrics.current
            next.next = lyrics.next
        } else {
            next.current = plainLyrics
        }
        publish(next)
        let status = onlineLyrics != nil ? "已匹配 LRCLIB 同步歌词" : timeline != nil ? "已同步歌词"
            : lyricTask != nil ? "正在查找同步歌词" : plainLyrics.isEmpty ? "这首歌暂无同步歌词" : "已读取静态歌词"
        if lyricsStatus != status { lyricsStatus = status }
    }

    private func publish(_ next: MusicSnapshot) {
        if !next.hasTrack { setLyricQuery(nil) }
        if next.renderKey != snapshot.renderKey || next.cover !== snapshot.cover { snapshot = next }
    }

    private func setLyricQuery(_ query: OnlineLyrics.Track?) {
        guard lyricQuery != query else { return }
        lyricTask?.cancel()
        lyricTask = nil
        lyricQuery = query
        onlineLyrics = nil
        guard let query else { return }
        lyricTask = Task { [weak self] in
            let lyrics = await OnlineLyrics.fetch(query)
            guard let self, !Task.isCancelled, self.lyricQuery == query else { return }
            self.lyricTask = nil
            self.onlineLyrics = lyrics
            self.refresh()
        }
    }

    private func seconds(_ time: Double) -> Int {
        time.isFinite ? Int(max(0, min(864_000, time))) : 0
    }
}
