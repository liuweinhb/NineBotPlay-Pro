// Copyright (c) 2026 NineBotPlay-Pro BMS integration
// SPDX-License-Identifier: AGPL-3.0-only
// Independent CoreBluetooth transport for SmartBMSBLEClient.
// It runs on its own CBCentralManager so a BMS can stay connected at the same
// time as the Ninebot vehicle NUS link used for projection.

import Foundation
import CoreBluetooth

private struct BMSChannel {
    let service: String
    let write: CBCharacteristic
    let notify: CBCharacteristic
}

final class BMSBluetoothTransport: NSObject, BMSBLETransport {
    var adapterState: BLEAdapterState = .unknown
    var onDiscoveredDevice: ((BLEDiscoveredDevice) -> Void)?
    var onConnected: ((String, String, String?) -> Void)?
    var onDisconnected: ((String?) -> Void)?
    var onNotification: ((Data) -> Void)?
    var onLog: ((String) -> Void)?

    private var central: CBCentralManager!
    private var peripherals: [String: CBPeripheral] = [:]
    private var connectedPeripheral: CBPeripheral?
    private var profile: BMSBLEProfile?
    private var pendingDeviceID: String?
    private var pendingNameHint: String?
    private var scanningForConnection = false
    private var channels: [BMSChannel] = []
    private var activeChannelIndex = 0
    private var didNotifyConnected = false

    override init() {
        super.init()
        central = CBCentralManager(delegate: self, queue: .main)
    }

    // MARK: - BMSBLETransport

    func startScan() {
        guard central.state == .poweredOn else {
            onLog?("蓝牙尚未就绪（\(central.state.rawValue)），暂不扫描 BMS")
            return
        }
        scanningForConnection = false
        central.scanForPeripherals(
            withServices: nil,
            options: [CBCentralManagerScanOptionAllowDuplicatesKey: true]
        )
    }

    func stopScan() {
        central.stopScan()
        scanningForConnection = false
    }

    func connect(deviceID: String?, nameHint: String, profile: BMSBLEProfile) {
        self.profile = profile
        self.pendingDeviceID = deviceID
        self.pendingNameHint = nameHint
        self.didNotifyConnected = false
        self.channels.removeAll()
        self.activeChannelIndex = 0
        if let id = deviceID, let peripheral = peripherals[id] {
            onLog?("连接已缓存的 BMS：\(peripheral.name ?? id)")
            central.connect(peripheral, options: nil)
        } else {
            scanningForConnection = true
            central.scanForPeripherals(withServices: nil, options: nil)
            onLog?("扫描目标 BMS：\(nameHint.isEmpty ? (deviceID ?? "自动") : nameHint)")
        }
    }

    func disconnect() {
        central.stopScan()
        scanningForConnection = false
        if let peripheral = connectedPeripheral {
            central.cancelPeripheralConnection(peripheral)
        }
        connectedPeripheral = nil
        channels.removeAll()
        profile = nil
        pendingDeviceID = nil
        pendingNameHint = nil
        onDisconnected?("主动断开")
    }

    func write(_ data: Data, preferWithResponse: Bool) {
        guard let peripheral = connectedPeripheral,
              channels.indices.contains(activeChannelIndex) else { return }
        let characteristic = channels[activeChannelIndex].write
        if preferWithResponse && characteristic.properties.contains(.write) {
            peripheral.writeValue(data, for: characteristic, type: .withResponse)
        } else if characteristic.properties.contains(.writeWithoutResponse) {
            peripheral.writeValue(data, for: characteristic, type: .withoutResponse)
        } else if characteristic.properties.contains(.write) {
            peripheral.writeValue(data, for: characteristic, type: .withResponse)
        }
    }

    func tryNextReadChannel() -> Bool {
        let next = activeChannelIndex + 1
        guard channels.indices.contains(next) else { return false }
        activateChannel(at: next)
        return true
    }

    // MARK: - Helpers

    private func activateChannel(at index: Int) {
        guard channels.indices.contains(index) else { return }
        activeChannelIndex = index
        didNotifyConnected = false
        let channel = channels[index]
        connectedPeripheral?.setNotifyValue(true, for: channel.notify)
    }

    private func matchesTarget(_ device: BLEDiscoveredDevice) -> Bool {
        if let id = pendingDeviceID, !id.isEmpty,
           device.id.caseInsensitiveCompare(id) == .orderedSame { return true }
        guard let hint = pendingNameHint?.trimmingCharacters(in: .whitespacesAndNewlines),
              !hint.isEmpty else { return false }
        let name = device.name.uppercased()
        return name.contains(hint.uppercased())
    }

    private static func manufacturerIDs(from data: Data?) -> [UInt16] {
        guard let data, data.count >= 2 else { return [] }
        return [UInt16(data[data.startIndex]) | (UInt16(data[data.startIndex + 1]) << 8)]
    }
}

// MARK: - CBCentralManagerDelegate

extension BMSBluetoothTransport: CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn: adapterState = .poweredOn
        case .poweredOff: adapterState = .poweredOff
        case .unauthorized: adapterState = .unauthorized
        case .unsupported: adapterState = .unsupported
        @unknown default: adapterState = .unknown
        }
        if central.state != .poweredOn {
            onDisconnected?("系统蓝牙不可用")
        }
    }

    func centralManager(
        _ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any],
        rssi RSSI: NSNumber
    ) {
        peripherals[peripheral.identifier.uuidString] = peripheral
        let services = (advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID])?
            .map { $0.uuidString.uppercased() } ?? []
        let name = (advertisementData[CBAdvertisementDataLocalNameKey] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            ?? peripheral.name
            ?? "BMS-\(peripheral.identifier.uuidString.prefix(6))"
        let device = BLEDiscoveredDevice(
            id: peripheral.identifier.uuidString,
            name: name,
            rssi: RSSI.intValue,
            advertisesNUS: services.contains { $0.hasPrefix("6E400001") },
            advertisedServiceUUIDs: services,
            manufacturerIDs: Self.manufacturerIDs(
                from: advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data
            ),
            isConnectable: (advertisementData[CBAdvertisementDataIsConnectable] as? Bool) ?? true
        )
        onDiscoveredDevice?(device)

        if scanningForConnection, matchesTarget(device) {
            scanningForConnection = false
            central.stopScan()
            onLog?("扫描命中目标 BMS \(name)（RSSI=\(RSSI.intValue)），正在建链…")
            central.connect(peripheral, options: nil)
        }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        central.stopScan()
        scanningForConnection = false
        connectedPeripheral = peripheral
        peripheral.delegate = self
        let serviceUUIDs = profile?.allCandidateServiceUUIDs ?? []
        let services = serviceUUIDs.compactMap { CBUUID(string: $0) }
        if services.isEmpty {
            peripheral.discoverServices(nil)
        } else {
            peripheral.discoverServices(services)
        }
    }

    func centralManager(
        _ central: CBCentralManager,
        didFailToConnect peripheral: CBPeripheral,
        error: Error?
    ) {
        onLog?("BMS 建链失败：\(error?.localizedDescription ?? "未知原因")")
        onDisconnected?(error?.localizedDescription ?? "BMS 建链失败")
    }

    func centralManager(
        _ central: CBCentralManager,
        didDisconnectPeripheral peripheral: CBPeripheral,
        error: Error?
    ) {
        guard connectedPeripheral?.identifier == peripheral.identifier else { return }
        connectedPeripheral = nil
        channels.removeAll()
        onDisconnected?(error?.localizedDescription ?? "BMS 链路断开")
    }
}

// MARK: - CBPeripheralDelegate

extension BMSBluetoothTransport: CBPeripheralDelegate {
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        if let error {
            onLog?("发现 BMS 服务失败：\(error.localizedDescription)")
            return
        }
        let services = peripheral.services ?? []
        if services.isEmpty {
            onLog?("未发现受支持的 BMS 服务")
            return
        }
        for service in services {
            peripheral.discoverCharacteristics(nil, for: service)
        }
    }

    func peripheral(
        _ peripheral: CBPeripheral,
        didDiscoverCharacteristicsFor service: CBService,
        error: Error?
    ) {
        if let error {
            onLog?("发现 BMS 特征失败：\(error.localizedDescription)")
            return
        }
        guard let profile else { return }
        let characteristics = (service.characteristics ?? []).map { characteristic in
            BMSBLECharacteristic(
                uuid: characteristic.uuid.uuidString.uppercased(),
                canWrite: characteristic.properties.contains(.write) ||
                    characteristic.properties.contains(.writeWithoutResponse),
                canNotify: characteristic.properties.contains(.notify) ||
                    characteristic.properties.contains(.indicate)
            )
        }
        let serviceID = service.uuid.uuidString.uppercased()
        let rawCharacteristics = service.characteristics ?? []
        for endpoint in profile.endpoints(forService: serviceID, characteristics: characteristics) {
            guard let writeIndex = endpoint.write,
                  rawCharacteristics.indices.contains(writeIndex),
                  rawCharacteristics.indices.contains(endpoint.notify) else { continue }
            let write = rawCharacteristics[writeIndex]
            let notify = rawCharacteristics[endpoint.notify]
            let channel = BMSChannel(service: serviceID, write: write, notify: notify)
            if !channels.contains(where: { $0.write.uuid == write.uuid && $0.notify.uuid == notify.uuid }) {
                channels.append(channel)
            }
        }
        if !channels.isEmpty, connectedPeripheral?.identifier == peripheral.identifier {
            activateChannel(at: 0)
        }
    }

    func peripheral(
        _ peripheral: CBPeripheral,
        didUpdateNotificationStateFor characteristic: CBCharacteristic,
        error: Error?
    ) {
        if let error {
            onLog?("开启 BMS 通知失败：\(error.localizedDescription)")
            return
        }
        guard channels.indices.contains(activeChannelIndex),
              characteristic.uuid == channels[activeChannelIndex].notify.uuid,
              !didNotifyConnected else { return }
        didNotifyConnected = true
        let name = peripheral.name ?? pendingNameHint ?? "蓝牙 BMS"
        onConnected?(name, peripheral.identifier.uuidString, channels[activeChannelIndex].service)
    }

    func peripheral(
        _ peripheral: CBPeripheral,
        didUpdateValueFor characteristic: CBCharacteristic,
        error: Error?
    ) {
        if let error {
            onLog?("BMS 通知读取失败：\(error.localizedDescription)")
            return
        }
        if let value = characteristic.value {
            onNotification?(value)
        }
    }

    func peripheral(
        _ peripheral: CBPeripheral,
        didWriteValueFor characteristic: CBCharacteristic,
        error: Error?
    ) {
        if let error {
            onLog?("BMS 写入失败：\(error.localizedDescription)")
        }
    }
}
