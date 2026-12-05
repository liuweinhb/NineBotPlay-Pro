import XCTest
import UIKit
@testable import NineRide
final class SmallScreenTests: XCTestCase {
    func testPacketBoundariesReconstructFrame() {
        let frame = Data((0..<2000).map { UInt8(truncatingIfNeeded: $0) })
        for mtu in [25, 64, 185, 244, 512] {
            var packetizer = SmallScreenPacketizer()
            let packets = packetizer.packets(frame: frame, timestamp: 123, keyframe: true, mtu: mtu)
            XCTAssertTrue(packets.allSatisfy { $0.count <= mtu })
            XCTAssertEqual(packets.reduce(Data()) { $0 + $1.dropFirst(24) }, frame)
            XCTAssertEqual(packets.last![1] & 0x80, 0x80)
            XCTAssertTrue(packets.dropLast().allSatisfy { $0[1] & 0x80 == 0 })
        }
    }
    func testMalformedFeedbackRejected() {
        for n in 0..<12 { XCTAssertNil(SmallScreenPacketizer.feedback(Data(repeating: 0, count: n))) }
        let h = SmallScreenPacketizer.heartbeat(index: 0x12345678)
        XCTAssertEqual(Array(h.suffix(8)), [0x78,0x56,0x34,0x12,0,0,0,0])
        XCTAssertEqual(SmallScreenPacketizer.feedback(h)?.values, [0x12345678,0])
        XCTAssertNil(SmallScreenPacketizer.feedback(h.dropLast()))
    }
    func testInvalidMTURejected() {
        var p = SmallScreenPacketizer()
        XCTAssertTrue(p.packets(frame: Data([1]), timestamp: 0, keyframe: true, mtu: 20).isEmpty)
    }
    func testEncoderProducesMPEGSequence() throws {
        let encoder = try XCTUnwrap(NRMPEGEncoder(fps: 10, bitRate: 128000))
        let format = UIGraphicsImageRendererFormat(); format.scale = 1
        let image = UIGraphicsImageRenderer(size: CGSize(width: 240, height: 320), format: format).image { ctx in
            UIColor.black.setFill(); ctx.fill(CGRect(x: 0, y: 0, width: 240, height: 320))
        }
        var output = Data(); var key = ObjCBool(false)
        for _ in 0..<8 { if let data = try encoder.encodeImage(image.cgImage!, keyframe: &key) { output.append(data) } }
        XCTAssertNotNil(output.range(of: Data([0,0,1,0xB3])))
    }
}
