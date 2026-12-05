import SwiftUI

struct ConnectionView: View {
    @ObservedObject var connection: NinebotVehicleConnection
    @ObservedObject var session: ProjectionSession
    @State private var pairingConfirm = false
    @State private var projectionConfirm = false
    @State private var forgetID: UUID?
    var body: some View {
        List {
            Section {
                Label(connection.status, systemImage: "antenna.radiowaves.left.and.right")
                if connection.readyForButtonPress { Text("现在短按车辆 P 键").font(.title3.bold()).foregroundStyle(.mint) }
                if connection.canBeginPairing { Button("建立本机配对") { pairingConfirm = true } }
                if connection.isPairing { Button("取消连接", role: .cancel) { connection.cancelPairing(); connection.stopScan() } }
            } header: { Text("连接状态") }
            Section("我的车辆") {
                if connection.garage.vehicles.isEmpty { Text("首次使用请扫描并配对车辆").foregroundStyle(.secondary) }
                ForEach(connection.garage.vehicles) { vehicle in
                    HStack {
                        Button { connection.selectVehicle(vehicle.id) } label: {
                            Label(vehicle.name, systemImage: connection.garage.selectedID == vehicle.id ? "checkmark.circle.fill" : "circle")
                        }.disabled(!connection.canChooseVehicle)
                        Spacer()
                        Button(role: .destructive) { forgetID = vehicle.id } label: { Image(systemName: "trash") }.disabled(!connection.canChooseVehicle)
                    }
                }
            }
            Section("附近车辆") {
                Button(connection.isScanning ? "停止扫描" : "扫描九号车辆") {
                    if connection.isScanning { connection.stopScan() } else { connection.startScan() }
                }.disabled(!connection.canScan && !connection.isScanning).accessibilityIdentifier("scanVehicles")
                ForEach(connection.devices) { device in
                    Button { connection.connectForPairing(device) } label: {
                        VStack(alignment: .leading, spacing: 5) { Text(device.name); Text(device.detail).font(.caption).foregroundStyle(.secondary) }
                    }.disabled(!device.isConnectable || !connection.canScan)
                }
                Text("打开车辆电源，靠近车辆。官方 App 若占用连接，请先断开。只在提示车机已就绪后按 P 键。").font(.footnote).foregroundStyle(.secondary)
            }
            Section("2.4 英寸投屏 · 实验功能") {
                Text(session.status)
                LabeledContent("画面来源", value: session.source.rawValue)
                if session.isRunning { Button("停止投屏", role: .destructive) { session.stop() } }
                else { Button("连接并测试投屏") { projectionConfirm = true }.disabled(connection.garage.selected == nil || !connection.canScan || (session.source == .photo && session.photoFrame == nil) || (session.source == .carPlay && session.carPlayPreview == nil)) }
                Text("MZ MIX / 1.5.6 已有出画反馈。仪表确认心跳后开始发送画面。").font(.footnote).foregroundStyle(.secondary)
                LabeledContent("已发送帧", value: "\(session.frames)")
                LabeledContent("编码耗时", value: "\(session.encodeMilliseconds) ms")
                LabeledContent("视频字节", value: "\(connection.videoBytesSent)")
            }
            Section("诊断") {
                ShareLink(item: session.diagnostics) { Label("导出连接诊断", systemImage: "square.and.arrow.up") }
                if connection.canClearStaleKey { Button("清除未完成配对记录", role: .destructive) { connection.clearStaleKey() } }
                Text("诊断包含车辆广播名称和服务信息，不包含配对密钥。连接失败后先导出，便于继续适配。").font(.footnote).foregroundStyle(.secondary)
            }
        }.navigationTitle("连接车辆")
            .confirmationDialog("建立本机配对", isPresented: $pairingConfirm, titleVisibility: .visible) {
                Button("请求配对") { connection.beginPairing() }
            } message: { Text("会向当前车辆申请本机蓝牙密钥，并由你在车辆上按 P 键确认。") }
            .confirmationDialog("停车状态下测试", isPresented: $projectionConfirm, titleVisibility: .visible) {
                Button("开始实验性投屏") { session.start() }
            } message: { Text("将打开仪表的投屏通道并发送当前来源的画面。") }
            .alert("删除本机配对记录？", isPresented: Binding(get: { forgetID != nil }, set: { if !$0 { forgetID = nil } })) {
                Button("取消", role: .cancel) { forgetID = nil }
                Button("删除", role: .destructive) { if let id = forgetID { connection.forgetVehicle(id) }; forgetID = nil }
            } message: { Text("删除后需要重新按 P 键配对。") }
    }
}
