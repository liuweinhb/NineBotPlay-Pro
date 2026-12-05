import Foundation

/// Experimental profile recovered from NBVideoStream 6.10.14 metadata and ARM64.
/// Vehicle acceptance must be verified; no Wi-Fi/H.264 fallback is sent to the small panel.
struct SmallScreenPacketizer {
    private(set) var sequence: UInt16 = 0
    var ssrc: UInt32 = 0
    mutating func packets(frame: Data, timestamp: UInt32, keyframe: Bool, mtu: Int) -> [Data] {
        let header = 20
        guard mtu > header, mtu <= 512, !frame.isEmpty, frame.count <= 128_000 else { return [] }
        var packets: [Data] = []
        for offset in stride(from: 0, to: frame.count, by: mtu - header) {
            let end = min(frame.count, offset + mtu - header)
            let first = offset == 0, last = end == frame.count
            var packet = Data([0x90, last ? 0xA0 : 0x20]) // MPEG video PT 32, extension present
            packet.appendBE(sequence); sequence &+= 1
            packet.appendBE(timestamp); packet.appendBE(ssrc)
            packet.append(contentsOf: [0, 0, 0, 1])
            // The official RTP header copies one 32-bit extension word and serializes it big-endian.
            let temporal = timestamp & 0x3ff
            packet.append(contentsOf: [0,
                (first ? 0x10 : 0) | (last ? 0x08 : 0) | (keyframe ? 1 : 2),
                UInt8(truncatingIfNeeded: temporal), UInt8(temporal >> 8) | 4])
            packet.append(frame.subdata(in: offset..<end)); packets.append(packet)
        }
        return packets
    }
    static func heartbeat(index: UInt32, mode: UInt32 = 0) -> Data {
        var result = Data([0x85, 0xCC, 0, 4, 0, 0, 0, 0, 0, 0, 0, 0])
        result.appendLE(index); result.appendLE(mode); return result
    }
    struct Feedback: Equatable { let subtype: UInt8; let values: [UInt32] }
    static func feedback(_ data: Data) -> Feedback? {
        let b = [UInt8](data)
        guard b.count >= 12, b[0] >> 6 == 2, b[1] == 204 else { return nil }
        let length = ((Int(b[2]) << 8 | Int(b[3])) + 1) * 4
        guard length == b.count, (length - 12) % 4 == 0 else { return nil }
        let values = stride(from: 12, to: length, by: 4).map { i in
            UInt32(b[i]) | UInt32(b[i+1]) << 8 | UInt32(b[i+2]) << 16 | UInt32(b[i+3]) << 24
        }
        return Feedback(subtype: b[0] & 31, values: values)
    }
}
private extension Data {
    mutating func appendBE<T: FixedWidthInteger>(_ value: T) { var v = value.bigEndian; Swift.withUnsafeBytes(of: &v) { append(contentsOf: $0) } }
    mutating func appendLE<T: FixedWidthInteger>(_ value: T) { var v = value.littleEndian; Swift.withUnsafeBytes(of: &v) { append(contentsOf: $0) } }
}
