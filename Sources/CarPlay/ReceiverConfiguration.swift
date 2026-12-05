import Foundation
import Darwin
import Security

struct ReceiverConfiguration {
    let name = "NineBotPlay Pro"
    let address: String
    let ssid: String
    let password: String
    var port: UInt16 = 0
    let wifiChannel: UInt8
    let deviceID: String
    static let canvasWidth = 480
    let width = Self.canvasWidth
    let height: Int
    let widthPhysicalMM = 125
    let maxFPS = 60
    let vehicleIcon: Data?
    let vehicleIconLabel: String

    init(address: String, ssid: String, password: String, channel: UInt8, reservedTop: Int,
         vehicleIcon: Data? = nil, vehicleIconLabel: String = CarPlayVehicleIcon.defaultLabel) throws {
        _ = try AccessoryMessages.WiFi(ssid: ssid, password: password, channel: channel)
        self.address = address
        self.ssid = ssid
        self.password = password
        wifiChannel = channel
        self.vehicleIcon = CarPlayVehicleIcon.validated(vehicleIcon) ?? CarPlayVehicleIcon.preset
        self.vehicleIconLabel = CarPlayVehicleIcon.normalizedLabel(vehicleIconLabel)
        height = Self.height(reservedTop: reservedTop)
        deviceID = try Self.persistentDeviceID()
    }

    static func height(reservedTop: Int) -> Int {
        let rows = SmallDisplay.height - min(max(reservedTop, SmallDisplay.clearance.lowerBound),
                                             SmallDisplay.clearance.upperBound)
        return max(320, Int((Double(rows) * Double(canvasWidth) / 240 / 2).rounded()) * 2)
    }

    static func wifiIPv4Address() -> String? {
        var first: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&first) == 0 else { return nil }
        defer { freeifaddrs(first) }
        var current = first
        while let entry = current {
            defer { current = entry.pointee.ifa_next }
            guard String(cString: entry.pointee.ifa_name) == "en0",
                  entry.pointee.ifa_flags & UInt32(IFF_UP) != 0,
                  let address = entry.pointee.ifa_addr, address.pointee.sa_family == UInt8(AF_INET) else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(address, socklen_t(address.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                let value = String(cString: host)
                if !value.hasPrefix("169.254."), !value.hasPrefix("0.") { return value }
            }
        }
        return nil
    }

    private static func persistentDeviceID() throws -> String {
        let key = "carPlay.receiverDeviceID"
        if let saved = UserDefaults.standard.string(forKey: key) { return saved }
        var bytes = [UInt8](repeating: 0, count: 6)
        let count = bytes.count
        guard SecRandomCopyBytes(kSecRandomDefault, count, &bytes) == errSecSuccess else {
            throw ProtocolError.malformed("无法创建本机接收编号")
        }
        bytes[0] = (bytes[0] | 2) & 0xfe
        let id = bytes.map { String(format: "%02X", $0) }.joined(separator: ":")
        UserDefaults.standard.set(id, forKey: key)
        return id
    }
}
