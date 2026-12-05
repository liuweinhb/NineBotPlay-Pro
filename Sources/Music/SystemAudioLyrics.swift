import AVFoundation
import Combine
#if canImport(ScreenCaptureKit) && !targetEnvironment(simulator)
import ScreenCaptureKit
import Speech
#endif

@MainActor final class SystemAudioLyrics: ObservableObject {
    @Published private(set) var status = "待启动"
    @Published private(set) var active = false
    @Published private(set) var line = ""
    private var stopEngine: (() -> Void)?
    private var generation = UUID()

    static var isAvailable: Bool {
        #if canImport(ScreenCaptureKit) && !targetEnvironment(simulator)
        if #available(iOS 27.0, *) { return true }
        #endif
        return false
    }

    var snapshot: MusicSnapshot {
        MusicSnapshot(title: "系统音频听写", externalID: active && !line.isEmpty ? generation.uuidString : "",
                      current: active ? line : "", playing: active)
    }

    func start(language: String) {
        #if canImport(ScreenCaptureKit) && !targetEnvironment(simulator)
        guard !active, #available(iOS 27.0, *) else { return }
        generation = UUID()
        let run = generation
        line = ""
        status = "正在准备本机语言模型"
        active = true
        let engine = SystemAudioLyricsEngine()
        engine.onStatus = { [weak self] status in
            guard let self, self.generation == run else { return }
            self.status = status
        }
        engine.onText = { [weak self] text in
            guard let self, self.generation == run else { return }
            let line = String(text.split(whereSeparator: \.isWhitespace).joined(separator: " ").suffix(42))
            if !line.isEmpty, self.line != line { self.line = line }
        }
        engine.onEnd = { [weak self] status in
            guard let self, self.generation == run else { return }
            self.stopEngine = nil
            self.active = false
            self.status = status
        }
        stopEngine = { engine.end("已停止系统音频听写") }
        engine.start(locale: Locale(identifier: language))
        #endif
    }

    func stop() { stopEngine?() }
}

#if canImport(ScreenCaptureKit) && !targetEnvironment(simulator)
@available(iOS 27.0, *)
@MainActor private final class SystemAudioLyricsEngine: NSObject, SCContentSharingPickerObserver, SCStreamDelegate {
    var onStatus: ((String) -> Void)?
    var onText: ((String) -> Void)?
    var onEnd: ((String) -> Void)?
    private var isActive = true
    private var observingPicker = false
    private var awaitingSelection = false
    private let picker = SCContentSharingPicker.shared
    private var prepareTask: Task<Void, Never>?
    private var resultTask: Task<Void, Never>?
    private var captureTask: Task<Void, Never>?
    private var analyzer: SpeechAnalyzer?
    private var stream: SCStream?
    private var output: SystemAudioSpeechOutput?

    func start(locale: Locale) {
        prepareTask = Task { [weak self] in
            guard let self else { return }
            do {
                guard let supported = await DictationTranscriber.supportedLocale(equivalentTo: locale) else {
                    self.end("此设备没有所选语言的本机听写模型")
                    return
                }
                guard self.isActive else { return }
                let transcriber = DictationTranscriber(locale: supported, preset: .progressiveLongDictation)
                if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
                    self.onStatus?("正在下载本机语言模型")
                    try await request.downloadAndInstall()
                }
                try Task.checkCancellation()
                let converter = try await AnalyzerInputConverter.converter(compatibleWith: [transcriber])
                let analyzer = SpeechAnalyzer(modules: [transcriber])
                guard self.isActive else { return }
                self.analyzer = analyzer
                let (sequence, continuation) = AsyncStream.makeStream(of: AnalyzerInput.self,
                                                                       bufferingPolicy: .bufferingNewest(48))
                self.output = SystemAudioSpeechOutput(converter: converter, input: continuation) { [weak self] in
                    Task { @MainActor in
                        guard let self, self.isActive else { return }
                        self.onStatus?("正在听写系统音频")
                    }
                }
                self.resultTask = Task { [weak self] in
                    do {
                        for try await result in transcriber.results {
                            guard let self, self.isActive else { return }
                            self.onText?(String(result.text.characters))
                        }
                    } catch {
                        guard let self, self.isActive else { return }
                        self.end("本机听写中断：\(error.localizedDescription)")
                    }
                }
                try await analyzer.start(inputSequence: sequence)
                guard self.isActive else { return }
                self.presentPicker()
            } catch {
                if self.isActive { self.end("无法启动本机听写：\(error.localizedDescription)") }
            }
        }
    }

    private func presentPicker() {
        var options = SCContentSharingPickerConfiguration()
        options.showsMicrophoneControl = false
        picker.defaultConfiguration = options
        picker.add(self)
        observingPicker = true
        awaitingSelection = true
        picker.isActive = true
        onStatus?("请在系统弹窗中允许共享")
        picker.present()
    }

    private func startCapture(filter: SCContentFilter) {
        guard isActive, awaitingSelection, let output else { return }
        awaitingSelection = false
        let configuration = SCStreamConfiguration()
        configuration.capturesAudio = true
        configuration.excludesCurrentProcessAudio = true
        configuration.channelCount = 1
        configuration.sampleRate = 48_000
        let selectedStream = SCStream(filter: filter, configuration: configuration, delegate: self)
        stream = selectedStream
        captureTask = Task { [weak self] in
            guard let self, self.isActive else { return }
            do {
                try selectedStream.addStreamOutput(output, type: .audio, sampleHandlerQueue: output.queue)
                self.onStatus?("等待其他 App 的音频")
                try await selectedStream.startCapture()
                if !self.isActive { try? await selectedStream.stopCapture() }
            } catch {
                if self.isActive { self.end("系统音频采集失败：\(error.localizedDescription)") }
            }
        }
    }

    func end(_ status: String) {
        guard isActive else { return }
        isActive = false
        awaitingSelection = false
        if observingPicker {
            picker.remove(self)
            picker.isActive = false
            observingPicker = false
        }
        prepareTask?.cancel()
        resultTask?.cancel()
        captureTask?.cancel()
        output?.finish()
        if let analyzer { Task { await analyzer.cancelAndFinishNow() } }
        if let stream { Task { try? await stream.stopCapture() } }
        stream = nil
        output = nil
        analyzer = nil
        onEnd?(status)
    }

    nonisolated func contentSharingPicker(_ picker: SCContentSharingPicker, didCancelFor stream: SCStream?) {
        Task { @MainActor in if awaitingSelection { end("已取消系统共享") } }
    }

    nonisolated func contentSharingPicker(_ picker: SCContentSharingPicker, didUpdateWith filter: SCContentFilter,
                                          for stream: SCStream?) {
        Task { @MainActor in startCapture(filter: filter) }
    }

    nonisolated func contentSharingPickerStartDidFailWithError(_ error: any Error) {
        Task { @MainActor in end("无法打开系统共享：\(error.localizedDescription)") }
    }

    nonisolated func stream(_ stream: SCStream, didStopWithError error: any Error) {
        Task { @MainActor in end("系统共享已停止") }
    }
}

@available(iOS 27.0, *)
private final class SystemAudioSpeechOutput: NSObject, SCStreamOutput, @unchecked Sendable {
    let queue = DispatchQueue(label: "NineRide.systemAudioLyrics", qos: .userInitiated)
    private let converter: AnalyzerInputConverter
    private let input: AsyncStream<AnalyzerInput>.Continuation
    private let firstAudio: @Sendable () -> Void
    private var hasAudio = false

    init(converter: AnalyzerInputConverter, input: AsyncStream<AnalyzerInput>.Continuation,
         firstAudio: @escaping @Sendable () -> Void) {
        self.converter = converter
        self.input = input
        self.firstAudio = firstAudio
    }

    func finish() { input.finish() }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .audio, let formatDescription = sampleBuffer.formatDescription,
              let streamDescription = CMAudioFormatDescriptionGetStreamBasicDescription(formatDescription),
              let format = AVAudioFormat(streamDescription: streamDescription),
              (1...8192).contains(sampleBuffer.numSamples),
              let pcm = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(sampleBuffer.numSamples))
        else { return }
        pcm.frameLength = pcm.frameCapacity
        guard (try? sampleBuffer.copyPCMData(fromRange: 0..<Int(pcm.frameLength), into: pcm.mutableAudioBufferList)) != nil,
              let inputs = try? converter.convert(pcm, at: nil), !inputs.isEmpty else { return }
        if !hasAudio {
            hasAudio = true
            firstAudio()
        }
        for part in inputs { input.yield(part) }
    }
}
#endif
