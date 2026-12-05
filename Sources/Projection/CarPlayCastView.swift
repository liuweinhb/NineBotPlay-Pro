import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

struct CarPlayCastView: View {
    @ObservedObject var session: ProjectionSession
    let openConnection: () -> Void
    @AppStorage("carPlay.ssid") private var ssid = ""
    @AppStorage("carPlay.openWiFi") private var openWiFi = false
    @AppStorage("carPlay.wifiChannel") private var channel = 36
    @AppStorage("carWithin.address") private var address = ""
    @AppStorage(CarPlayVehicleIcon.customKey) private var customVehicleIcon = Data()
    @State private var vehiclePhoto: PhotosPickerItem?
    @State private var vehiclePhotoError = ""
    @State private var password = ""
    @State private var importStatus = "尚未导入"
    @State private var hasIdentity = false
    @State private var importing = false
    @State private var confirmRemoval = false
    #if DEBUG
    @State private var completedTestTouches = 0
    private var isTestingTouch: Bool { ProcessInfo.processInfo.arguments.contains("--verify-carplay-touch") }
    private static let testFrames: CarPlayFrameStore = {
        let frames = CarPlayFrameStore()
        let image = UIGraphicsImageRenderer(size: CGSize(width: 480, height: 572)).image { context in
            UIColor.systemIndigo.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 480, height: 572))
        }
        frames.publish(image.cgImage)
        return frames
    }()
    #endif

    private var previewFrames: CarPlayFrameStore {
        #if DEBUG
        if isTestingTouch { return Self.testFrames }
        #endif
        return session.phoneFrames
    }

    private var hasPreview: Bool {
        #if DEBUG
        if isTestingTouch { return true }
        #endif
        return session.hasCarPlayFrame
    }

    var body: some View {
        Form {
            Section {
                Label("启动本机 CarPlay 前，请让 iPhone 加入 Wi-Fi。", systemImage: "wifi")
                    .font(.subheadline)
                if session.isLocalCarPlayRunning {
                    Button("停止本机 CarPlay", systemImage: "stop.circle", role: .destructive) {
                        session.stopCarPlay()
                    }
                } else {
                    Button {
                        session.beginLocalCarPlay(ssid: ssid.trimmingCharacters(in: .whitespacesAndNewlines),
                                                  password: openWiFi ? "" : password,
                                                  channel: UInt8(clamping: channel), vehicleIcon: customVehicleIcon)
                    } label: {
                        PrimaryActionLabel(title: "启动本机 CarPlay", icon: "play.circle.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.capsule)
                    .disabled(!hasIdentity || ssid.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                              (!openWiFi && !(8...63).contains(password.utf8.count)))
                    .accessibilityIdentifier("startLocalCarPlay")
                }
                Text(session.carPlayStatus).font(.footnote).foregroundStyle(.secondary)
            } header: {
                Text("本机 CarPlay")
            }

            Section("Wi-Fi 设置") {
                TextField("当前 Wi-Fi 名称", text: $ssid)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .accessibilityIdentifier("carPlayWiFiName")
                Toggle("开放网络（无密码）", isOn: $openWiFi)
                if !openWiFi {
                    SecureField("Wi-Fi 密码", text: $password)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                }
                DisclosureGroup("高级设置") {
                    Stepper("兼容信道 · \(channel)", value: $channel, in: 1...196)
                }
            }.disabled(session.isLocalCarPlayRunning)

            Section("配件认证") {
                if CarPlayIdentityVault.hasBundledIdentity {
                    Label(importStatus, systemImage: hasIdentity ? "checkmark.shield" : "exclamationmark.shield")
                        .font(.subheadline)
                } else {
                    Button(hasIdentity ? "更换认证文件" : "导入认证文件", systemImage: "lock.shield") { importing = true }
                        .accessibilityIdentifier("importCarPlayIdentity")
                    Text(importStatus).font(.footnote).foregroundStyle(.secondary)
                    if hasIdentity {
                        Button("移除认证文件", role: .destructive) { confirmRemoval = true }
                    }
                }
            }.disabled(session.isLocalCarPlayRunning)

            previewSection
            vehicleIconSection

            Section {
                DisclosureGroup("接收外部 CarWithin 画面") {
                    TextField("CarWithin 浏览器地址", text: $address)
                        .keyboardType(.URL).textContentType(.URL)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .accessibilityIdentifier("carWithinAddress")
                    Button("连接外部画面源", systemImage: "play.circle") {
                        session.source = .carPlay
                        session.beginCarPlay(address)
                    }.disabled(CarWithinFeed.endpoint(address) == nil)
                    if !session.isLocalCarPlayRunning && session.carPlayStatus != "未连接" {
                        Button("断开外部画面源", role: .destructive) { session.stopCarPlay() }
                    }
                }
            }
        }
        .navigationTitle("CarPlay").navigationBarTitleDisplayMode(.inline)
        .onAppear { refreshIdentity() }
        .task(id: vehiclePhoto) {
            guard let vehiclePhoto else { return }
            let data = try? await vehiclePhoto.loadTransferable(type: Data.self)
            guard !Task.isCancelled else { return }
            if let data, let icon = CarPlayVehicleIcon.icon(from: data) {
                customVehicleIcon = icon
                vehiclePhotoError = ""
            } else {
                vehiclePhotoError = "无法读取这张图片"
            }
            self.vehiclePhoto = nil
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
            do {
                try CarPlayIdentityVault.importFiles(result.get())
                refreshIdentity()
            } catch let error as CarPlayIdentityVault.VaultError {
                importStatus = error.localizedDescription
            } catch {
                importStatus = "无法从文件 App 读取认证文件"
            }
        }
        .confirmationDialog("移除本机配件认证？", isPresented: $confirmRemoval, titleVisibility: .visible) {
            Button("移除", role: .destructive) {
                do { try CarPlayIdentityVault.remove(); refreshIdentity() }
                catch { importStatus = "无法删除本机认证记录" }
            }
        }
    }

    private var vehicleIconSection: some View {
        Section("CarPlay 车标") {
            HStack(spacing: 12) {
                if let png = CarPlayVehicleIcon.validated(customVehicleIcon) ?? CarPlayVehicleIcon.preset,
                   let image = UIImage(data: png) {
                    Image(uiImage: image).resizable().frame(width: 44, height: 44)
                        .accessibilityHidden(true)
                }
                Text(customVehicleIcon.isEmpty ? "九号电摩" : "自定义车标")
            }
            PhotosPicker(selection: $vehiclePhoto, matching: .images) {
                Label("从相册选择车标", systemImage: "photo")
            }.accessibilityIdentifier("pickCarPlayIcon")
            if !customVehicleIcon.isEmpty {
                Button("恢复默认车标") { customVehicleIcon = Data(); vehiclePhotoError = "" }
            }
            if !vehiclePhotoError.isEmpty { Text(vehiclePhotoError).foregroundStyle(.secondary) }
            Text("车标显示在 CarPlay 主屏幕。更换图片后重新启动本机 CarPlay 生效。")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    private var touchHandler: ((Double, Double, Bool) -> Void)? {
        #if DEBUG
        if isTestingTouch { return { _, _, down in if !down { completedTestTouches += 1 } } }
        #endif
        guard session.isLocalCarPlayRunning else { return nil }
        return { x, y, down in session.sendCarPlayTouch(x: x, y: y, down: down) }
    }

    private var previewSection: some View {
        Section("2.4 英寸预览") {
            if hasPreview {
                CarPlayPhonePreview(frames: previewFrames, reservedTop: session.reservedTop,
                                    onTouch: touchHandler)
                    .aspectRatio(0.75, contentMode: .fit)
                    .frame(maxWidth: 320)
                    .clipShape(.rect(cornerRadius: 12))
                    .frame(maxWidth: .infinity)
                #if DEBUG
                if isTestingTouch {
                    Text(String(completedTestTouches)).accessibilityIdentifier("carPlayTouchCount")
                }
                #endif
            } else {
                Text("等待画面").foregroundStyle(.secondary)
            }
            if session.isRunning {
                Button("查看车机连接", action: openConnection)
            } else if session.canStartProjection && (session.source == .carPlay || session.source == .music) {
                Button { session.start() } label: {
                    PrimaryActionLabel(title: session.source == .music ? "一键投屏当前音乐" : "一键投屏到车机", icon: "play.rectangle.fill")
                }.buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
            } else {
                Button("前往连接车机", action: openConnection)
            }
            Text("仪表顶部保留 \(session.reservedTop) px。画面按比例排在状态区下方，输出仍为 240 × 320。本机预览可触控。").font(.footnote).foregroundStyle(.secondary)
        }
    }

    private func refreshIdentity() {
        do {
            _ = try CarPlayIdentityVault.load()
            hasIdentity = true
            importStatus = CarPlayIdentityVault.hasBundledIdentity
                ? "已内置配件认证，可直接使用"
                : "已校验证书与私钥，保存在本机钥匙串"
        } catch let error as CarPlayIdentityVault.VaultError {
            hasIdentity = false
            importStatus = error.localizedDescription
        } catch {
            hasIdentity = false
            importStatus = "无法读取本机认证记录"
        }
    }
}
