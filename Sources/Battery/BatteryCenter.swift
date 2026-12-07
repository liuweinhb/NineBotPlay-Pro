// Copyright (c) 2026 NineBotPlay-Pro BMS integration
// SPDX-License-Identifier: AGPL-3.0-only
// Owns the independent BLE BMS client, Xiaoha advertisement reader and the
// unified battery values consumed by the projected dashboard.

import Foundation
import SwiftUI
import Combine

@MainActor
final class BatteryCenter: ObservableObject {
    @Published var config: BMSConfig = .default {
        didSet { if ready { persist() } }
    }
    @Published var xiaohaEnabled = false {
        didSet { if ready { persist() } }
    }
    @Published var xiaohaBoundPrefix = "" {
        didSet { if ready { persist() } }
    }
    @Published var xiaohaBoundDeviceID = "" {
        didSet { if ready { persist() } }
    }
    @Published var xiaohaScanIntervalSec: Double = 20 {
        didSet { if ready { persist() } }
    }

    @Published private(set) var state: BMSConnectionState = .disconnected
    @Published private(set) var telemetry = BMSTelemetry()
    @Published private(set) var devices: [BLEDiscoveredDevice] = []
    @Published private(set) var latestXiaohaReading: XiaohaBatteryReading?
    @Published private(set) var logs: [String] = []
    @Published private(set) var scanning = false

    private let transport: BMSBluetoothTransport
    private let client: SmartBMSBLEClient
    private let defaults: UserDefaults
    private var ready = false
    private let configKey = "battery.bms.config.v1"
    private let xiaohaKey = "battery.xiaoha.settings.v1"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.transport = BMSBluetoothTransport()
        self.client = SmartBMSBLEClient(transport: self.transport)
        load()

        client.onStateChanged = { [weak self] value in
            Task { @MainActor in
                self?.state = value
                if case .disconnected = value { self?.scanning = false }
            }
        }
        client.onTelemetryUpdated = { [weak self] value in
            Task { @MainActor in self?.telemetry = value }
        }
        client.onLog = { [weak self] message in
            Task { @MainActor in self?.appendLog(message) }
        }
        // SmartBMSBLEClient owns transport.onDisconnected / onNotification /
        // onConnected / onLog callbacks. Only add the discovery hook here.
        transport.onDiscoveredDevice = { [weak self] device in
            Task { @MainActor in self?.handleDiscovered(device) }
        }
        ready = true
    }

    // MARK: - Public controls

    func startScan() {
        scanning = true
        devices.removeAll()
        latestXiaohaReading = nil
        transport.startScan()
        appendLog("开始扫描独立蓝牙 BMS / 小哈锂电广播")
    }

    func stopScan() {
        scanning = false
        transport.stopScan()
    }

    func select(_ device: BLEDiscoveredDevice) {
        config.deviceNameHint = device.name
        config.preferredDeviceID = device.id
        if config.kind == .auto,
           let inferred = BMSDriverRegistry.inferKind(for: device) {
            config.kind = inferred.kind
        }
        config.enabled = true
        client.updateConfig(config)
        appendLog("已选择电池设备：\(device.name) · \(kindLabel(for: device))")
    }

    func connect() {
        guard config.isDeviceConfigured else {
            appendLog("请先扫描并选择一块蓝牙 BMS / 计量模块")
            return
        }
        config.enabled = true
        client.updateConfig(config)
        client.connect(config: config)
    }

    func disconnect() {
        client.disconnect()
        scanning = false
    }

    /// Called when projection starts so a configured battery link comes back automatically.
    func connectIfConfiguredForStream() {
        guard config.enabled, config.autoConnectOnStream, config.isDeviceConfigured,
              !state.isActive else { return }
        connect()
    }

    var summary: String {
        if config.enabled, telemetry.hasValidBatteryData {
            let percent = telemetry.socPercent.map { "\($0)%" } ?? "—"
            return "BMS \(percent) · \(telemetry.detectedProtocolLabel ?? config.kind.shortBadge)"
        }
        if let reading = latestXiaohaReading, readingFresh(reading) {
            return "小哈锂电 \(reading.percent)%"
        }
        if config.enabled { return state.statusText }
        return "电池来源未启用"
    }

    var hasBatteryData: Bool {
        (config.enabled && telemetry.hasValidBatteryData) ||
            (latestXiaohaReading.map(readingFresh) ?? false)
    }

    // MARK: - Dashboard feed

    /// Merges independent BMS / Xiaoha data into the dashboard snapshot.
    /// Vehicle BLE registers are applied first by ProjectionSession; active BMS
    /// values then take precedence because they are the user-selected battery source.
    func apply(to snapshot: inout DialSnapshot) {
        if config.enabled, telemetry.hasValidBatteryData {
            if let soc = telemetry.socPercent { snapshot.vehicleBattery = soc }
            if let volts = telemetry.packVoltageVolts, volts > 0 { snapshot.vehicleVoltage = volts }
            if let watts = telemetry.dischargePowerWatts {
                snapshot.motorPower = Int(watts.rounded())
            }
            snapshot.batteryCurrent = telemetry.currentAmps
            snapshot.batteryTemperature = telemetry.mosfetTempC ?? telemetry.temperaturesC.first
            snapshot.cellDelta = telemetry.deltaCellMillivolts
            snapshot.batterySource = telemetry.detectedProtocolLabel ?? config.kind.shortBadge
        }

        if let reading = latestXiaohaReading, readingFresh(reading) {
            if snapshot.vehicleBattery == nil || !config.enabled {
                snapshot.vehicleBattery = reading.percent
                snapshot.batterySource = "小哈"
            }
        }
    }

    // MARK: - Private

    private func handleDiscovered(_ device: BLEDiscoveredDevice) {
        if let index = devices.firstIndex(where: { $0.id == device.id }) {
            devices[index] = device
        } else if BMSDriverRegistry.inferKind(for: device) != nil || device.xiaohaReading != nil {
            devices.append(device)
        }

        guard xiaohaEnabled, let reading = device.xiaohaReading,
              XiaohaAdvertisementParser.matchesBinding(
                  reading,
                  boundPrefix: xiaohaBoundPrefix.isEmpty ? nil : xiaohaBoundPrefix,
                  boundDeviceID: xiaohaBoundDeviceID.isEmpty ? nil : xiaohaBoundDeviceID
              ) else { return }

        if let current = latestXiaohaReading, reading.observedAt < current.observedAt { return }
        latestXiaohaReading = reading
    }

    private func readingFresh(_ reading: XiaohaBatteryReading) -> Bool {
        Date().timeIntervalSince(reading.observedAt) <= 90
    }

    private func kindLabel(for device: BLEDiscoveredDevice) -> String {
        if device.xiaohaReading != nil { return "小哈锂电广播" }
        if let inferred = BMSDriverRegistry.inferKind(for: device) {
            return inferred.kind.displayName
        }
        return "蓝牙电池设备"
    }

    private func appendLog(_ message: String) {
        logs.insert(message, at: 0)
        if logs.count > 40 { logs.removeLast(logs.count - 40) }
    }

    private func load() {
        if let data = defaults.data(forKey: configKey),
           let decoded = try? JSONDecoder().decode(BMSConfig.self, from: data) {
            config = decoded
        }
        if let data = defaults.data(forKey: xiaohaKey),
           let decoded = try? JSONDecoder().decode([String: String].self, from: data) {
            xiaohaEnabled = decoded["enabled"] == "1"
            xiaohaBoundPrefix = decoded["prefix"] ?? ""
            xiaohaBoundDeviceID = decoded["deviceID"] ?? ""
            xiaohaScanIntervalSec = Double(decoded["interval"] ?? "20") ?? 20
        }
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(config) {
            defaults.set(data, forKey: configKey)
        }
        let values: [String: String] = [
            "enabled": xiaohaEnabled ? "1" : "0",
            "prefix": xiaohaBoundPrefix,
            "deviceID": xiaohaBoundDeviceID,
            "interval": String(xiaohaScanIntervalSec)
        ]
        defaults.set(try? JSONEncoder().encode(values), forKey: xiaohaKey)
    }
}
