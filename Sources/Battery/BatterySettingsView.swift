// Copyright (c) 2026 NineBotPlay-Pro BMS integration
// SPDX-License-Identifier: AGPL-3.0-only

import SwiftUI

struct BatterySettingsView: View {
    @ObservedObject var battery: BatteryCenter

    var body: some View {
        List {
            Section("电池来源") {
                Toggle("启用独立蓝牙 BMS", isOn: binding(\.enabled))
                Picker("协议", selection: binding(\.kind)) {
                    ForEach(BMSKind.allCases) { kind in
                        Text(kind.displayName).tag(kind)
                    }
                }
                Text(battery.config.kind.subtitle)
                    .font(.footnote).foregroundStyle(.secondary)
                LabeledContent("当前状态", value: battery.summary)
                if battery.config.enabled {
                    Button(battery.state.isActive ? "断开 BMS" : "连接 BMS") {
                        if battery.state.isActive { battery.disconnect() } else { battery.connect() }
                    }
                }
            }

            Section("小哈锂电") {
                Toggle("读取小哈锂电 BLE 广播", isOn: $battery.xiaohaEnabled)
                TextField("绑定电池前缀（可选，如 HBB1000000001）", text: $battery.xiaohaBoundPrefix)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                TextField("绑定设备 UUID（可选）", text: $battery.xiaohaBoundDeviceID)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                if let reading = battery.latestXiaohaReading {
                    LabeledContent("广播电量", value: "\(reading.percent)%")
                    LabeledContent("设备", value: reading.rawName)
                    LabeledContent("信号", value: "\(reading.rssi) dBm")
                } else {
                    Text("开启后靠近电池即可读取 HBB…SOCxxx 广播，无需配对。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }

            Section("扫描设备") {
                Button(battery.scanning ? "停止扫描" : "扫描蓝牙电池/BMS") {
                    if battery.scanning { battery.stopScan() } else { battery.startScan() }
                }
                if battery.devices.isEmpty {
                    Text(battery.scanning ? "正在搜索…" : "尚未发现兼容设备。请靠近 BMS 或电池，并确认其蓝牙已开启。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                ForEach(battery.devices) { device in
                    Button {
                        battery.select(device)
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(device.name)
                                Spacer()
                                Text("\(device.rssi) dBm").font(.caption).foregroundStyle(.secondary)
                            }
                            Text(deviceLabel(device)).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }

            Section("实时数据") {
                LabeledContent("SOC", value: battery.telemetry.socPercent.map { "\($0)%" } ?? "—")
                LabeledContent("总电压", value: battery.telemetry.packVoltageVolts.map { String(format: "%.1f V", $0) } ?? "—")
                LabeledContent("电流", value: battery.telemetry.currentAmps.map { String(format: "%.1f A", $0) } ?? "—")
                LabeledContent("功率", value: battery.telemetry.dischargePowerWatts.map { String(format: "%.0f W", $0) } ?? "—")
                LabeledContent("温度", value: (battery.telemetry.mosfetTempC ?? battery.telemetry.temperaturesC.first).map { String(format: "%.0f °C", $0) } ?? "—")
                LabeledContent("单体压差", value: battery.telemetry.deltaCellMillivolts.map { "\($0) mV" } ?? "—")
                LabeledContent("协议", value: battery.telemetry.detectedProtocolLabel ?? battery.config.kind.shortBadge)
                if let fault = battery.telemetry.faultSummary { Text(fault).font(.footnote).foregroundStyle(.orange) }
            }

            Section("诊断") {
                ForEach(battery.logs.prefix(20), id: \.self) { line in
                    Text(line).font(.caption2).foregroundStyle(.secondary)
                }
                Text("所有 BMS 操作均为只读查询，不会修改保护板参数、不会锁电，也不会向车辆发送控车指令。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("蓝牙 BMS / 小哈锂电")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func binding<K>(_ keyPath: ReferenceWritableKeyPath<BMSConfig, K>) -> Binding<K> {
        Binding(
            get: { battery.config[keyPath: keyPath] },
            set: { battery.config[keyPath: keyPath] = $0 }
        )
    }

    private func deviceLabel(_ device: BLEDiscoveredDevice) -> String {
        if let reading = device.xiaohaReading { return "小哈锂电广播 · \(reading.percent)%" }
        if let inferred = BMSDriverRegistry.inferKind(for: device) {
            return "\(inferred.kind.displayName) · 匹配度 \(inferred.score)"
        }
        return device.advertisedServiceUUIDs.joined(separator: ", ")
    }
}
