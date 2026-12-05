import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

struct MusicSettingsView: View {
    @ObservedObject var music: MusicLibrary
    @Environment(\.dismiss) private var dismiss
    private enum ImportKind { case audio, lyrics }
    @State private var importKind = ImportKind.audio
    @State private var importing = false
    @State private var cover: PhotosPickerItem?

    var body: some View {
        NavigationStack {
            Form {
                Section("音乐文件") {
                    Button("选择音频", systemImage: "music.note") { beginImport(.audio) }
                        .disabled(music.loading)
                    Button("导入同步歌词（LRC）", systemImage: "text.alignleft") { beginImport(.lyrics) }
                        .disabled(!music.snapshot.hasTrack || music.loading)
                    PhotosPicker(selection: $cover, matching: .images) {
                        Label("更换专辑封面", systemImage: "photo")
                    }.disabled(!music.snapshot.hasTrack || music.loading)
                    if music.loading { ProgressView() }
                    if !music.status.isEmpty { Text(music.status).font(.footnote).foregroundStyle(.secondary) }
                }
                Section("投屏显示") {
                    Picker("布局", selection: $music.theme) {
                        ForEach(MusicTheme.allCases) { Text($0.rawValue).tag($0) }
                    }.pickerStyle(.navigationLink)
                    Text("投屏显示在本应用中播放的音频。歌词按 LRC 时间戳滚动；支持 MP3、M4A 等 iOS 可播放的音频。").font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("音乐投屏")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("完成") { dismiss() } }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: importKind == .audio ? [.audio] : [.item]) { result in
            guard case let .success(url) = result else { return }
            switch importKind {
            case .audio: Task { await music.importAudio(url) }
            case .lyrics: music.importLyrics(url)
            }
        }
        .task(id: cover) {
            if let cover, let data = try? await cover.loadTransferable(type: Data.self), !Task.isCancelled {
                music.importCover(data)
            }
        }
    }

    private func beginImport(_ kind: ImportKind) {
        importKind = kind
        importing = true
    }
}
