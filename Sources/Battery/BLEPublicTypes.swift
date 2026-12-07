// Copyright (c) 2026 NineBotPlay-Pro BMS integration
// SPDX-License-Identifier: AGPL-3.0-only
// Minimal BLE value types required by the ported NinebotDash BMS drivers.
// These are deliberately local to this target so the BMS protocol stack can be
// reused without pulling in the vehicle BLE transport.

import Foundation

public enum BLEAdapterState: String, Sendable, Equatable {
    case unknown
    case poweredOn
    case poweredOff
    case unauthorized
    case unsupported
}

public struct BLEDiscoveredDevice: Identifiable, Sendable, Equatable {
    public let id: String
    public let name: String
    public let rssi: Int
    public let advertisesNUS: Bool
    public let advertisedServiceUUIDs: [String]
    public let manufacturerIDs: [UInt16]
    public let isConnectable: Bool

    public init(
        id: String,
        name: String,
        rssi: Int,
        advertisesNUS: Bool = false,
        advertisedServiceUUIDs: [String] = [],
        manufacturerIDs: [UInt16] = [],
        isConnectable: Bool = true
    ) {
        self.id = id
        self.name = name
        self.rssi = rssi
        self.advertisesNUS = advertisesNUS
        self.advertisedServiceUUIDs = advertisedServiceUUIDs
        self.manufacturerIDs = manufacturerIDs
        self.isConnectable = isConnectable
    }

    /// Parsed Xiaoha lithium battery broadcast, e.g. `HBB1000000001SOC046`.
    public var xiaohaReading: XiaohaBatteryReading? {
        XiaohaAdvertisementParser.parse(
            name: name,
            deviceID: id,
            rssi: rssi,
            advertisedServiceUUIDs: advertisedServiceUUIDs
        )
    }
}
