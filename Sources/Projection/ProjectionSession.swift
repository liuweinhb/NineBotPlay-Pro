import SwiftUI
import Combine

enum ProjectionSource: String, CaseIterable, Identifiable {
    case dashboard = "主题"
    case photo = "照片"
    case carPlay = "CarPlay"
    var id: Self { self }
}

@MainActor final class ProjectionSession: ObservableObject {
    @Published private(set) var status = "尚未开始"
    @Published private(set) var isRunning = false
    @Published private(set) var receiverResponded = false
    @Published private(set) var frames = 0
    @Published private(set) var dropped = 0
    @Published private(set) var encodeMilliseconds = 0
    let connection = NinebotVehicleConnection()
    @Published var source: ProjectionSource = .dashboard {
        didSet {
            guard oldValue != source else { return }
            if source != .carPlay { stopCarPlay() }
            resetPicture()
        }
    }
    @Published var photoFrame: UIImage? {
        didSet { cachedPhotoFrame = nil }
    }
    private var cachedPhotoFrame: CGImage?
    @Published private(set) var carPlayStatus = "未连接"
    @Published private(set) var carPlayPreview: UIImage?
    var reservedTop = SmallDisplay.defaultReservedTop {
        didSet { if oldValue != reservedTop { resetPicture() } }
    }
    private var carPlayFeed: CarWithinFeed?
    private var carPlayTimer: Timer?
    private var latestCarPlayImage: CGImage?
    private var cachedCarPlayFrame: UIImage?
    private var lastFrameKey: String?
    private var cachedDashboard: CGImage?
    private var lastTick = Date.distantPast
    private var background = false
    var configuration = DialConfiguration.preset(.pulse)
    var snapshot = DialSnapshot()
    private var timer: Timer?
    private let queue = DispatchQueue(label: "NineRide.encoder", qos: .userInitiated)
    private var encoder: NRMPEGEncoder?
    private var encoding = false
    private var packetizer = SmallScreenPacketizer()
    private var epoch = UUID()
    private var started = Date()
    private var channelStarted: Date?
    private var lastHeartbeat = Date.distantPast
    private var lastReply = Date.distantPast
    private var heartbeatIndex: UInt32 = 0
    private var pendingHeartbeats: [UInt32] = []
    private var frameIndex: UInt32 = 0

    func beginCarPlay(_ address: String) {
        stopCarPlay()
        guard let endpoint = CarWithinFeed.endpoint(address) else {
            carPlayStatus = "请输入 CarWithin 显示的浏览器地址"
            return
        }
        let feed = CarWithinFeed()
        carPlayFeed = feed
        carPlayStatus = "等待 CarWithin 画面"
        feed.start(endpoint)
        carPlayTimer = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refreshCarPlay() }
        }
        if let carPlayTimer { RunLoop.main.add(carPlayTimer, forMode: .common) }
    }
    func stopCarPlay() {
        carPlayFeed?.stop()
        carPlayFeed = nil
        carPlayTimer?.invalidate()
        carPlayTimer = nil
        latestCarPlayImage = nil
        cachedCarPlayFrame = nil
        carPlayPreview = nil
        carPlayStatus = "未连接"
    }
    private func refreshCarPlay() {
        guard let feed = carPlayFeed else { return }
        let (image, message) = feed.current(now: Date())
        if carPlayStatus != message { carPlayStatus = message }
        guard let image else {
            latestCarPlayImage = nil; cachedCarPlayFrame = nil
            if carPlayPreview != nil { carPlayPreview = nil }
            return
        }
        guard latestCarPlayImage !== image else { return }
        latestCarPlayImage = image
        cachedCarPlayFrame = SmallDisplay.compose(UIImage(cgImage: image), reservedTop: reservedTop, fill: false)
        if !background { carPlayPreview = cachedCarPlayFrame }
    }
    private func resetPicture() {
        lastFrameKey = nil
        cachedPhotoFrame = nil
        latestCarPlayImage = nil
        refreshCarPlay()
    }
    func setBackground(_ value: Bool) {
        background = value
        if !value, isRunning { tick() }
    }
    private func outputFrame(now: Date) -> CGImage? {
        if source == .photo {
            if cachedPhotoFrame == nil, let photoFrame {
                cachedPhotoFrame = SmallDisplay.compose(photoFrame, reservedTop: reservedTop, fill: false).cgImage
            }
            return cachedPhotoFrame
        }
        if source == .carPlay { return cachedCarPlayFrame?.cgImage }

        var live = snapshot
        live.demo = false
        live.date = now
        live.vehicleBattery = connection.dashboardValue(.charge, now: now).map(Int.init)
        live.vehicleVoltage = connection.dashboardValue(.voltage, now: now)
        live.motorPower = connection.dashboardValue(.motorPower, now: now).map(Int.init)
        let fields = [configuration.primary] + configuration.secondary
        let metadata = [configuration.theme.rawValue, configuration.accent.rawValue, String(configuration.showLabels),
                        configuration.customText, String(reservedTop)]
        let key = (metadata + fields.flatMap {
            [$0.rawValue, live.value($0, custom: configuration.customText)]
        }).joined(separator: "\u{1f}")
        if key == lastFrameKey, let cachedDashboard { return cachedDashboard }
        let renderer = ImageRenderer(content: DialView(configuration: configuration, snapshot: live, reservedTop: reservedTop))
        renderer.scale = 1
        renderer.isOpaque = true
        cachedDashboard = renderer.cgImage
        lastFrameKey = key
        return cachedDashboard
    }

    func start() {
        guard !isRunning, connection.garage.selected != nil else { return }
        encoder = NRMPEGEncoder(fps: 10, bitRate: 128_000)
        guard encoder != nil else { status = "MPEG-2 编码器初始化失败"; return }
        epoch = UUID(); started = Date(); channelStarted = nil
        lastTick = Date(); encoding = false; resetPicture()
        frames = 0; dropped = 0; receiverResponded = false
        pendingHeartbeats = []; packetizer = SmallScreenPacketizer()
        lastReply = .distantPast; lastHeartbeat = .distantPast
        isRunning = true; status = "正在连接车辆"
        connection.onVideoFeedback = { [weak self] data in self?.receive(data) }
        connection.startProjection()
        timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        if let timer { RunLoop.main.add(timer, forMode: .common) }
    }
    func stop(_ reason: String = "已停止") {
        epoch = UUID(); timer?.invalidate(); timer = nil
        isRunning = false; receiverResponded = false; encoding = false
        encoder = nil; cachedDashboard = nil; connection.clearVideo(); connection.stopProjection(); status = reason
        if source == .carPlay { stopCarPlay() }
    }
    private func receive(_ data: Data) {
        guard isRunning, let feedback = SmallScreenPacketizer.feedback(data) else { return }
        if feedback.subtype == 5, let value = feedback.values.first, pendingHeartbeats.contains(value) {
            pendingHeartbeats.removeAll { $0 == value }; lastReply = Date(); receiverResponded = true
        } else if feedback.subtype == 1 {
            // Receiver lost state; stop rather than continue a broken prediction chain.
            stop("仪表报告丢帧，请重新开始以恢复关键帧")
        } else if feedback.subtype == 2 || feedback.subtype == 3 {
            stop("仪表请求调整编码参数，已停止。请导出连接诊断以继续适配。")
        }
    }
    private func tick() {
        guard isRunning else { return }
        let now = Date()
        // After iOS suspends the app, solicit a fresh acknowledgement instead of
        // timing out on the previous heartbeat or continuing an old GOP.
        if now.timeIntervalSince(lastTick) > 7, connection.phase == .active {
            epoch = UUID()
            encoding = false
            encoder = NRMPEGEncoder(fps: 10, bitRate: 128_000)
            receiverResponded = false
            pendingHeartbeats.removeAll()
            channelStarted = now
            lastHeartbeat = .distantPast
        }
        lastTick = now
        if connection.phase == .failed || connection.phase == .unavailable { stop(connection.status); return }
        guard connection.phase == .active, connection.videoChannelReady else {
            status = connection.phase == .active ? "未发现小屏视频通道" : connection.status
            if channelStarted != nil {
                started = now
                channelStarted = nil
                receiverResponded = false
                pendingHeartbeats.removeAll()
                lastHeartbeat = .distantPast
            }
            if now.timeIntervalSince(started) > 40 { stop("连接或视频服务确认超时") }
            return
        }
        if channelStarted == nil { channelStarted = Date() }
        if Date().timeIntervalSince(lastHeartbeat) >= 1 {
            heartbeatIndex &+= 1; pendingHeartbeats.append(heartbeatIndex)
            pendingHeartbeats = Array(pendingHeartbeats.suffix(8))
            connection.queueControl(SmallScreenPacketizer.heartbeat(index: heartbeatIndex))
            lastHeartbeat = Date()
        }
        let deadline = receiverResponded ? lastReply : (channelStarted ?? started)
        guard Date().timeIntervalSince(deadline) < 8 else { stop("仪表未确认小屏心跳，已停止发送；请导出诊断"); return }
        guard receiverResponded else { status = "等待仪表心跳确认"; return }
        guard !encoding, connection.videoQueueEmpty, let encoder else { dropped += 1; return }
        if source == .dashboard {
            connection.pollDashboard(fields: Set([configuration.primary] + configuration.secondary), now: now)
        }
        guard let image = outputFrame(now: now) else {
            status = source == .carPlay ? carPlayStatus : "请先准备投屏画面"
            return
        }
        encoding = true; let generation = epoch
        queue.async { [weak self] in
            let begin = Date(); var keyframe = ObjCBool(false)
            do {
                let data = try encoder.encode(image, keyframe: &keyframe)
                let duration = Int(Date().timeIntervalSince(begin) * 1000)
                Task { @MainActor in
                    guard let self, self.epoch == generation, self.isRunning else { return }
                    self.encoding = false; self.encodeMilliseconds = duration
                    guard !data.isEmpty else { return }
                    self.frameIndex &+= 1
                    let packets = self.packetizer.packets(frame: data, timestamp: self.frameIndex * 100,
                        keyframe: keyframe.boolValue, mtu: self.connection.videoMTU)
                    guard !packets.isEmpty, self.connection.queueVideo(packets) else {
                        self.stop("视频分包或发送队列异常"); return
                    }
                    self.frames += 1; self.status = "正在发送 · 请以仪表实际画面为准"
                }
            } catch {
                Task { @MainActor in
                    guard let self, self.epoch == generation else { return }
                    self.stop(error.localizedDescription)
                }
            }
        }
    }
    var diagnostics: String {
        "NineBotPlay Pro 0.4.2 / iOS \(UIDevice.current.systemVersion)\n" +
        "MZ MIX 2024 / dashboard 1.5.6 (user supplied)\n" +
        "session=\(status)\nBLE=\(connection.phase.rawValue)\n" +
        "MTU=\(connection.videoMTU) bytes=\(connection.videoBytesSent) frames=\(frames) skipped=\(dropped)\n" +
        "GATT=\(connection.discoveredVideoCharacteristics.joined(separator: "; "))\n" +
        connection.debugLogs.joined(separator: "\n")
    }
}

// Each encoder instance is confined to the serial encoding queue after initialization.
extension NRMPEGEncoder: @unchecked Sendable {}
