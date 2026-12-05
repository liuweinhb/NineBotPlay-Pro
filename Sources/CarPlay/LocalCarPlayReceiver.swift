import CoreGraphics
import Foundation
import Network

/// CarWithin RTSP control, reduced to the same iPhone and its authenticated
/// screen/HID streams. No browser server or remote controller is opened.
final class LocalCarPlayReceiver {
    private let queue = DispatchQueue(label: "NineRide.CarPlay.receiver")
    private let frames: CarPlayFrameStore

    init(frames: CarPlayFrameStore) { self.frames = frames }
    private var decoder: NRCarPlayDecoder?
    private var codec: VideoCodec?
    private var listener: NWListener?
    private var connection: NWConnection?
    private var control: Control?
    var onReady: ((UInt16) -> Void)?
    var onControl: (() -> Void)?
    var onFailure: ((String) -> Void)?

    private final class Control {
        var parser = RTSPParser()
        var authenticated = false
        let setup: PairSetup
        let verify: PairVerify
        var cipher: ControlCipher?
        var media: CarPlayMediaSession?
        let streams = CarPlayMediaSession.VerifiedMediaStreams()

        init(keys: AirPlayCredentials) {
            setup = PairSetup(identifier: keys.identifier, signingKey: keys.signingKey) {
                try keys.saveController($0, key: $1)
            }
            verify = PairVerify(identifier: keys.identifier, signingKey: keys.signingKey) {
                try? keys.controller($0)
            }
        }
    }

    func start(config: ReceiverConfiguration, identity: AccessoryIdentity, keys: AirPlayCredentials) {
        queue.async { [self] in
            close()
            do {
                guard let address = IPv4Address(config.address) else {
                    throw ProtocolError.malformed("无效的本机 Wi-Fi 地址")
                }
                let parameters = NWParameters.tcp
                parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(address), port: .any)
                let candidate = try NWListener(using: parameters)
                let features = CarPlayInfo.features(audio: false)
                let txt = NWTXTRecord([
                    "deviceid": config.deviceID,
                    "features": String(format: "0x%x,0x%x", UInt32(truncatingIfNeeded: features), UInt32(truncatingIfNeeded: features >> 32)),
                    "flags": "0x4", "model": "NineBotPlayPro1,1", "srcvers": "509.11", "protovers": "1.1",
                    "pi": keys.identifier,
                    "pk": keys.signingKey.publicKey.rawRepresentation.map { String(format: "%02x", $0) }.joined()
                ])
                candidate.service = NWListener.Service(name: config.name, type: "_airplay._tcp", txtRecord: txt)
                listener = candidate
                candidate.stateUpdateHandler = { [weak self, weak candidate] state in
                    guard let self, let candidate, self.listener === candidate else { return }
                    switch state {
                    case .ready:
                        guard let port = candidate.port?.rawValue, port != 0 else {
                            self.fail("CarPlay 监听未取得端口"); return
                        }
                        DispatchQueue.main.async { self.onReady?(port) }
                    case .failed:
                        self.fail("无法开启本机 CarPlay，请检查 Wi-Fi 和本地网络权限")
                    default: break
                    }
                }
                candidate.newConnectionHandler = { [weak self, weak candidate] connection in
                    guard let self, let candidate, self.listener === candidate,
                          self.connection == nil,
                          case .hostPort(let host, _) = connection.endpoint,
                          String(describing: host) == config.address else { connection.cancel(); return }
                    let control = Control(keys: keys)
                    self.connection = connection
                    self.control = control
                    connection.stateUpdateHandler = { [weak self, weak connection] state in
                        guard let self, let connection, self.connection === connection else { return }
                        switch state {
                        case .ready:
                            DispatchQueue.main.async { self.onControl?() }
                            self.receive(connection, control: control, config: config, identity: identity)
                        case .failed, .cancelled:
                            self.fail("CarPlay 控制会话已断开")
                        default: break
                        }
                    }
                    connection.start(queue: self.queue)
                }
                candidate.start(queue: queue)
            } catch {
                fail("无法建立本机 CarPlay 监听")
            }
        }
    }

    func lastFrame() -> CGImage? { frames.latest() }

    func stop() { queue.async { [self] in close() } }

    func touch(x: UInt16, y: UInt16, down: Bool) {
        queue.async { [weak self] in
            self?.control?.media?.touch([.init(slot: 0, x: x, y: y, down: down)])
        }
    }

    private func fail(_ message: String) {
        close()
        DispatchQueue.main.async { self.onFailure?(message) }
    }

    private func close() {
        let old = connection
        connection = nil
        old?.cancel()
        control?.media?.stop()
        control = nil
        listener?.cancel()
        listener = nil
        clearFrame()
    }

    private func clearFrame() {
        decoder = nil
        codec = nil
        frames.publish(nil)
    }

    private func receive(_ connection: NWConnection, control: Control, config: ReceiverConfiguration,
                         identity: AccessoryIdentity) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 32_768) { [weak self, weak connection] data, _, complete, error in
            guard let self, let connection, self.connection === connection else { return }
            do {
                var input = data ?? Data()
                while true {
                    let plain = try control.cipher?.receive(input) ?? input
                    guard let request = try control.parser.append(plain, maximumRequests: 1).first else { break }
                    let response = try self.respond(request, control: control, config: config, identity: identity)
                    let encoded = response.encoded(for: request)
                    let bytes = try control.cipher?.encrypt(encoded) ?? encoded
                    connection.send(content: bytes, completion: .contentProcessed { error in
                        if error != nil { connection.cancel() }
                    })
                    input = Data()
                    if control.cipher == nil, let keys = control.verify.keys {
                        control.cipher = ControlCipher(readKey: keys.read, writeKey: keys.write)
                        input = control.parser.takeBufferedData()
                    }
                }
                if complete || error != nil { self.fail("本机 CarPlay 已断开") }
                else { self.receive(connection, control: control, config: config, identity: identity) }
            } catch {
                self.fail("iOS CarPlay 会话未通过验证或媒体协商")
            }
        }
    }

    private func respond(_ request: RTSPRequest, control: Control, config: ReceiverConfiguration,
                         identity: AccessoryIdentity) throws -> RTSPResponse {
        switch (request.method, request.target.components(separatedBy: "?")[0]) {
        case ("OPTIONS", _), ("POST", "/feedback"): return RTSPResponse()
        case ("GET", "/info"), ("POST", "/info"):
            let info = try PropertyListSerialization.data(fromPropertyList: CarPlayInfo.build(config), format: .binary, options: 0)
            return RTSPResponse(body: info, contentType: "application/x-apple-binary-plist")
        case ("POST", "/auth-setup"):
            let response = try MFiSAP.respond(to: request.body, identity: identity)
            control.authenticated = true
            return RTSPResponse(body: response)
        case ("POST", "/pair-setup"), ("POST", "/pair-verify"):
            guard control.cipher == nil else { return RTSPResponse(status: 455, reason: "Invalid state") }
            let body: Data
            if request.target.hasPrefix("/pair-setup") { body = try control.setup.handle(request.body) }
            else { body = try control.verify.handle(request.body) }
            return RTSPResponse(body: body, contentType: "application/pairing+tlv8")
        case ("SETUP", _):
            guard control.authenticated, control.cipher != nil, let secret = control.verify.mediaSecret else {
                return RTSPResponse(status: 403, reason: "Authentication required")
            }
            let media: CarPlayMediaSession
            if let active = control.media { media = active }
            else {
                media = CarPlayMediaSession(queue: queue, secret: secret, peerAddress: config.address,
                                            hevc: false, verifiedStreams: control.streams)
                media.onVideo = { [weak self] data, codec in self?.decode(data, codec: codec) }
                media.onVideoSourceState = { [weak self] _, active in if !active { self?.clearFrame() } }
                control.media = media
            }
            do {
                return RTSPResponse(body: try media.setup(request.body), contentType: "application/x-apple-binary-plist")
            } catch is CarPlayMediaSession.VerifiedMediaStreams.Refusal {
                return RTSPResponse(status: 455, reason: "Invalid stream")
            }
        case ("RECORD", _):
            return control.media == nil ? RTSPResponse(status: 455, reason: "Invalid state") : RTSPResponse()
        case ("POST", "/command"):
            return control.cipher == nil ? RTSPResponse(status: 403, reason: "Authentication required") : RTSPResponse()
        case ("TEARDOWN", _):
            guard control.cipher != nil else { return RTSPResponse(status: 403, reason: "Authentication required") }
            if try control.media?.teardown(request.body) == true {
                control.media = nil
                clearFrame()
            }
            return RTSPResponse()
        default:
            return RTSPResponse(status: 501, reason: "Not implemented")
        }
    }

    private func decode(_ data: Data, codec newCodec: VideoCodec) {
        if codec != newCodec {
            decoder = NRCarPlayDecoder(hevc: newCodec == .h265, maximumWidth: 480, maximumHeight: 640)
            codec = newCodec
        }
        if let frame = decoder?.decodeAccessUnit(data) { frames.publish(frame) }
    }
}
