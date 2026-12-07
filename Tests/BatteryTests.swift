import XCTest
@testable import NineRide

final class BatteryTests: XCTestCase {
    func testXiaohaAdvertisementParsing() {
        let reading = XiaohaAdvertisementParser.parse(
            name: "HBB1000000001SOC046",
            deviceID: "AAAA-BBBB",
            rssi: -58
        )
        XCTAssertEqual(reading?.percent, 46)
        XCTAssertEqual(reading?.devicePrefix, "HBB1000000001")
        XCTAssertEqual(reading?.rawName, "HBB1000000001SOC046")

        XCTAssertNil(XiaohaAdvertisementParser.parse(name: "HBB1000000001SOC101", deviceID: "X", rssi: -60))
        XCTAssertNil(XiaohaAdvertisementParser.parse(name: "OTHERSOC046", deviceID: "X", rssi: -60))
    }

    func testXiaohaBinding() {
        let reading = XiaohaAdvertisementParser.parse(name: "HBB1000000001SOC046", deviceID: "AAAA-BBBB", rssi: -58)!
        XCTAssertTrue(XiaohaAdvertisementParser.matchesBinding(reading, boundPrefix: nil, boundDeviceID: nil))
        XCTAssertTrue(XiaohaAdvertisementParser.matchesBinding(reading, boundPrefix: "HBB1000000001", boundDeviceID: nil))
        XCTAssertFalse(XiaohaAdvertisementParser.matchesBinding(reading, boundPrefix: "HBB999", boundDeviceID: nil))
    }

    func testJBDReadOnlyCommands() {
        XCTAssertEqual(Array(JBDBMSDriver.basicInfoCommand), [0xDD, 0xA5, 0x03, 0x00, 0xFF, 0xFD, 0x77])
        XCTAssertEqual(Array(JBDBMSDriver.cellVoltagesCommand), [0xDD, 0xA5, 0x04, 0x00, 0xFF, 0xFC, 0x77])
    }

    func testDialSnapshotBatteryFields() {
        var snapshot = DialSnapshot()
        snapshot.vehicleBattery = 72
        snapshot.batteryCurrent = -18.5
        snapshot.batteryTemperature = 31
        snapshot.cellDelta = 12
        XCTAssertEqual(snapshot.value(.vehicleBattery, custom: ""), "72")
        XCTAssertEqual(snapshot.value(.batteryCurrent, custom: ""), "-18.5")
        XCTAssertEqual(snapshot.value(.batteryTemperature, custom: ""), "31")
        XCTAssertEqual(snapshot.value(.cellDelta, custom: ""), "12")
    }
}
