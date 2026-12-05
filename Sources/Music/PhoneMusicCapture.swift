import Combine
import MediaPlayer
import UIKit

enum MusicCaptureSource: String, CaseIterable, Identifiable {
    case local = "本地音频"
    case appleMusic = "Apple Music"
    case systemAudio = "系统音频听写"
    case carPlay = "CarPlay 歌词"

    var id: Self { self }
}

@MainActor final class PhoneMusicCapture: ObservableObject {
    @Published var source: MusicCaptureSource {
        didSet {
            defaults.set(source.rawValue, forKey: "music.captureSource")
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
    @Published var carPlayTitleIsLyric: Bool {
        didSet {
            defaults.set(carPlayTitleIsLyric, forKey: "music.carPlayTitleIsLyric")
            if source == .carPlay { refreshCarPlay() }
        }
    }
    @Published var usesOnlineLyrics: Bool {
        didSet {
            defaults.set(usesOnlineLyrics, forKey: "music.onlineLyrics")
            refresh()
        }
    }

    private let defaults: UserDefaults
    private var timer: Timer?
    private var selected = false
    private var appleTrack: AppleTrack?
    private var carPlayTrack: CarPlayMusicInfo?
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

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        usesOnlineLyrics = defaults.bool(forKey: "music.onlineLyrics")
        carPlayTitleIsLyric = defaults.object(forKey: "music.carPlayTitleIsLyric") as? Bool ?? true
        let key = "music.captureSource"
        let saved = defaults.string(forKey: key)
        if saved == "CarPlay 正在播放" {
            source = .local
            defaults.set(MusicCaptureSource.local.rawValue, forKey: key)
        } else {
            let restored = MusicCaptureSource(rawValue: saved ?? "") ?? .local
            source = restored == .systemAudio && !SystemAudioLyrics.isAvailable ? .local : restored
        }
    }

    deinit { timer?.invalidate(); lyricTask?.cancel() }

    func observeWhileSelected(_ selected: Bool) {
        self.selected = selected
        updateAuthorizationIfNeeded()
        refresh()
    }

    func receiveCarPlayMusic(_ state: CarPlayMusicInfo?) {
        carPlayTrack = state
        if source == .carPlay { refresh() }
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
        let observing = (selected && source == .appleMusic) || (source == .carPlay && carPlayTrack != nil)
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
        if source == .carPlay { refreshCarPlay(); return }
        guard observing else { setLyricQuery(nil); return }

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
        let nativeLyrics = appleTrack?.lyrics
        let plainLyrics = appleTrack?.staticLyrics ?? ""
        let album = item.albumTitle ?? ""
        var next = MusicSnapshot(title: title, artist: item.artist ?? "", cover: appleTrack?.cover,
                                 origin: album.isEmpty ? "Apple Music" : album, externalID: key,
                                 duration: seconds(item.playbackDuration), playing: player.playbackState == .playing)
        let time = player.currentPlaybackTime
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

    private func refreshCarPlay() {
        setLyricQuery(nil)
        guard let info = carPlayTrack, !info.title.isEmpty || !info.artist.isEmpty else {
            publish(MusicSnapshot())
            if !lyricsStatus.isEmpty { lyricsStatus = "" }
            return
        }
        let title = carPlayTitleIsLyric && !info.artist.isEmpty ? info.artist : info.title
        let artist = carPlayTitleIsLyric ? "" : info.artist
        let displayedTitle = title.isEmpty ? "CarPlay 音乐" : title
        let line = carPlayTitleIsLyric && info.title != title ? info.title : ""
        let snapshot = MusicSnapshot(title: displayedTitle, artist: artist, cover: info.artwork,
                                     origin: info.album.isEmpty ? info.app : info.album,
                                     externalID: "carPlay-" + displayedTitle,
                                     current: line, second: seconds(info.position(at: ProcessInfo.processInfo.systemUptime)),
                                     duration: seconds(info.duration), playing: info.playing)
        publish(snapshot)
        let status = line.isEmpty ? "已接收 CarPlay 曲目信息" : "正在接收滚动歌词"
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
