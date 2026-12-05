import SwiftUI
import Combine

@MainActor final class ProjectionSession: ObservableObject {
    @Published private(set) var status = "尚未开始"
    @Published private(set) var isRunning = false
    @Published private(set) var receiverResponded = false
    @Published private(set) var frames = 0
    @Published private(set) var dropped = 0
    @Published private(set) var encodeMilliseconds = 0
    let connection = NinebotVehicleConnection()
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

    func start() {
        guard !isRunning, connection.garage.selected != nil else { return }
        encoder = NRMPEGEncoder(fps: 10, bitRate: 128_000)
        guard encoder != nil else { status = "MPEG-2 编码器初始化失败"; return }
        epoch = UUID(); started = Date(); channelStarted = nil
        frames = 0; dropped = 0; receiverResponded = false
        pendingHeartbeats = []; packetizer = SmallScreenPacketizer()
        lastReply = .distantPast; lastHeartbeat = .distantPast
        isRunning = true; status = "正在连接车辆"
        connection.onVideoFeedback = { [weak self] data in self?.receive(data) }
        connection.startProjection()
        timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }
    func stop(_ reason: String = "已停止") {
        epoch = UUID(); timer?.invalidate(); timer = nil
        isRunning = false; receiverResponded = false; encoding = false
        encoder = nil; connection.clearVideo(); connection.stopProjection(); status = reason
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
        if connection.phase == .failed || connection.phase == .unavailable { stop(connection.status); return }
        guard connection.phase == .active, connection.videoChannelReady else {
            status = connection.phase == .active ? "未发现小屏视频通道" : connection.status
            if Date().timeIntervalSince(started) > 40 { stop("连接或视频服务确认超时") }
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
        var live = snapshot
        live.demo = false // Sample vehicle values must never reach the instrument.
        let renderer = ImageRenderer(content: DialView(configuration: configuration, snapshot: live))
        renderer.scale = 1; renderer.isOpaque = true
        guard let image = renderer.cgImage else { stop("无法生成表盘画面"); return }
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
        "NineRide 0.3.1 / iOS \(UIDevice.current.systemVersion)\n" +
        "MZ MIX 2024 / dashboard 1.5.6 (user supplied)\n" +
        "session=\(status)\nBLE=\(connection.phase.rawValue)\n" +
        "MTU=\(connection.videoMTU) bytes=\(connection.videoBytesSent) frames=\(frames) skipped=\(dropped)\n" +
        "GATT=\(connection.discoveredVideoCharacteristics.joined(separator: "; "))\n" +
        connection.debugLogs.joined(separator: "\n")
    }
}

// Each encoder instance is confined to the serial encoding queue after initialization.
extension NRMPEGEncoder: @unchecked Sendable {}
