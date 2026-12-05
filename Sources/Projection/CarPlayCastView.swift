import SwiftUI
import UniformTypeIdentifiers

struct CarPlayCastView: View {
    @ObservedObject var session: ProjectionSession
    let openConnection: () -> Void
    @AppStorage("carPlay.ssid") private var ssid = ""
    @AppStorage("carPlay.openWiFi") private var openWiFi = false
    @AppStorage("carPlay.wifiChannel") private var channel = 36
    @AppStorage("carWithin.address") private var address = ""
    @State private var password = ""
    @State private var importStatus = "尚未导入"
    @State private var hasIdentity = false
    @State private var importing = false
    @State private var confirmRemoval = false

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
                                                  channel: UInt8(clamping: channel))
                    } label: {
                        Label("启动本机 CarPlay", systemImage: "play.circle.fill")
                            .frame(maxWidth: .infinity, minHeight: 30)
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

            Section("2.4 英寸预览") {
                if let image = session.carPlayPreview {
                    TouchCarPlayPreview(image: image, session: session)
                } else {
                    Text("等待画面").foregroundStyle(.secondary)
                }
                if session.isRunning {
                    Button("查看车机连接", action: openConnection)
                } else if session.canStartProjection && session.source == .carPlay {
                    Button("一键投屏到车机", systemImage: "play.rectangle.fill") { session.start() }
                        .buttonStyle(.borderedProminent)
                } else {
                    Button("前往连接车机", action: openConnection)
                }
                Text("仪表顶部保留 \(session.reservedTop) px。画面按比例排在状态区下方，输出仍为 240 × 320。本机预览可触控。").font(.footnote).foregroundStyle(.secondary)
            }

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

private struct TouchCarPlayPreview: View {
    let image: UIImage
    @ObservedObject var session: ProjectionSession
    @State private var touching = false

    var body: some View {
        Image(uiImage: image)
            .clipShape(.rect(cornerRadius: 12))
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { gesture in
                    guard session.isLocalCarPlayRunning else { return }
                    if !touching {
                        guard session.carPlayTouchPoint(gesture.startLocation) != nil else { return }
                        touching = true
                    }
                    if let point = session.carPlayTouchPoint(gesture.location, clamp: true) {
                        session.sendCarPlayTouch(x: point.x, y: point.y, down: true)
                    }
                }
                .onEnded { gesture in
                    if touching, let point = session.carPlayTouchPoint(gesture.location, clamp: true) {
                        session.sendCarPlayTouch(x: point.x, y: point.y, down: false)
                    }
                    touching = false
                }, including: session.isLocalCarPlayRunning ? .all : .none)
            .frame(maxWidth: .infinity)
            .accessibilityLabel("车机画面预览")
            .onDisappear {
                if touching { session.sendCarPlayTouch(x: 0, y: 0, down: false) }
                touching = false
            }
    }
}
