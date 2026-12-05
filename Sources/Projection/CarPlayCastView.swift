import SwiftUI

struct CarPlayCastView: View {
    @ObservedObject var session: ProjectionSession
    @AppStorage("carWithin.address") private var address = ""
    var body: some View {
        Form {
            Section("画面来源") {
                TextField("CarWithin 浏览器地址", text: $address)
                    .keyboardType(.URL).textContentType(.URL)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .accessibilityIdentifier("carWithinAddress")
                Button("连接画面源", systemImage: "play.circle") {
                    session.source = .carPlay
                    session.beginCarPlay(address)
                }.disabled(CarWithinFeed.endpoint(address) == nil)
                if session.carPlayStatus != "未连接" {
                    Button("断开画面源", role: .destructive) { session.stopCarPlay() }
                }
                Text(session.carPlayStatus).foregroundStyle(.secondary)
            }
            Section("2.4 英寸预览") {
                if let image = session.carPlayPreview {
                    Image(uiImage: image)
                        .clipShape(.rect(cornerRadius: 12))
                        .frame(maxWidth: .infinity)
                        .accessibilityLabel("车机画面预览")
                } else {
                    Text("等待画面").foregroundStyle(.secondary)
                }
                NavigationLink("连接车机并开始投屏") {
                    ConnectionView(connection: session.connection, session: session)
                }.disabled(session.source != .carPlay || session.carPlayPreview == nil)
            }
            Section("使用方式") {
                Text("先在 CarWithin 启动 CarPlay 和浏览器输出，再填入它显示的地址。同一台手机运行时可尝试用 127.0.0.1 加同一端口。")
                Text("画面保持比例放入状态栏下方，小屏仅显示视频，操作和声音留在来源设备。")
            }.font(.footnote)
        }.navigationTitle("CarPlay").navigationBarTitleDisplayMode(.inline)
    }
}
