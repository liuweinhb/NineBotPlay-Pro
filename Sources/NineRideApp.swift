import SwiftUI
import CoreLocation

@main struct NineRideApp: App {
    var body: some Scene { WindowGroup { HomeView().preferredColorScheme(.dark) } }
}

enum DialTheme: String, CaseIterable, Identifiable {
    case pulse, track, glacier, daylight
    var id: String { rawValue }
    var title: String { switch self { case .pulse: return "电光脉冲"; case .track: return "赛道橙线"; case .glacier: return "冰川极简"; case .daylight: return "日光高对比" } }
    var subtitle: String { switch self { case .pulse: return "青绿能量环 · 夜骑"; case .track: return "橙色分段尺 · 运动"; case .glacier: return "冰蓝大数字 · 专注"; case .daylight: return "白底黑字 · 日间" } }
    var accent: Color { switch self { case .pulse: return Color(red: 0.25, green: 1, blue: 0.75); case .track: return .orange; case .glacier: return .cyan; case .daylight: return .black } }
    var background: Color { self == .daylight ? .white : Color(red: 0.025, green: 0.04, blue: 0.06) }
    var ink: Color { self == .daylight ? .black : .white }
}

struct DialView: View {
    let theme: DialTheme
    let speed: Int?
    let demo: Bool
    var connected: Bool = false
    var body: some View {
        VStack(spacing: 10) {
            HStack { Text("N / RIDE").fontWeight(.black); Spacer(); Image(systemName: demo ? "play.circle" : "location.fill") }
                .font(.system(size: 14)).foregroundStyle(theme.accent)
            ZStack {
                if theme == .pulse {
                    Circle().trim(from: 0.12, to: 0.88).stroke(theme.accent.opacity(0.2), style: StrokeStyle(lineWidth: 8, lineCap: .round)).rotationEffect(.degrees(90))
                    Circle().trim(from: 0.12, to: 0.12 + 0.76 * min(Double(speed ?? 0) / 80, 1)).stroke(theme.accent, style: StrokeStyle(lineWidth: 8, lineCap: .round)).rotationEffect(.degrees(90))
                }
                VStack(spacing: -2) {
                    Text(speed.map(String.init) ?? "—").font(.system(size: 78, weight: .black, design: .rounded)).monospacedDigit().minimumScaleFactor(0.7).lineLimit(1)
                    Text("km/h").font(.system(size: 18, weight: .semibold)).foregroundStyle(theme.accent)
                }
            }.frame(height: 166)
            if theme == .track {
                HStack(spacing: 4) { ForEach(0..<12) { i in RoundedRectangle(cornerRadius: 2).fill(i < (speed ?? 0) / 7 ? theme.accent : theme.accent.opacity(0.15)).frame(height: 9) } }
            } else { Rectangle().fill(theme.accent.opacity(0.5)).frame(height: 2) }
            HStack {
                VStack(alignment: .leading, spacing: 4) { Text("车辆电量").font(.system(size: 14)); Text(demo ? "86 %" : "— %").font(.system(size: 25, weight: .bold, design: .rounded)) }
                Spacer()
                VStack(alignment: .trailing, spacing: 4) { Text("电压").font(.system(size: 14)); Text(demo ? "72.6 V" : "— V").font(.system(size: 25, weight: .bold, design: .rounded)) }
            }
            Text(demo ? "演示数据" : (connected ? "GPS 速度 · 车辆电量未接入" : "GPS 速度 · 车辆未连接")).font(.system(size: 12, weight: .medium)).foregroundStyle(theme.ink.opacity(0.65))
        }.padding(.horizontal, 16).padding(.top, 20).padding(.bottom, 12)
            .frame(width: 240, height: 320).foregroundStyle(theme.ink).background(theme.background)
    }
}

final class SpeedLocation: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published var speed: Int?
    @Published var status = "尚未启用定位"
    private let manager = CLLocationManager()
    private var wantsUpdates = false
    private var lastFix: Date?
    private var timer: Timer?
    override init() { super.init(); manager.delegate = self; manager.desiredAccuracy = kCLLocationAccuracyBest }
    func start() {
        wantsUpdates = true
        manager.requestWhenInUseAuthorization()
        if manager.authorizationStatus == .authorizedWhenInUse || manager.authorizationStatus == .authorizedAlways { manager.startUpdatingLocation(); status = "正在获取 GPS" }
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            guard let self = self, let date = self.lastFix, Date().timeIntervalSince(date) > 10 else { return }
            self.speed = nil; self.status = "GPS 信号已过期"
        }
    }
    func stop() { wantsUpdates = false; manager.stopUpdatingLocation(); timer?.invalidate(); timer = nil; speed = nil; status = "定位已暂停" }
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        switch manager.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse: if wantsUpdates { manager.startUpdatingLocation(); status = "正在获取 GPS" }
        case .denied, .restricted: speed = nil; status = "请在系统设置中允许定位"
        default: break
        }
    }
    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let fix = locations.last, abs(fix.timestamp.timeIntervalSinceNow) < 10, fix.horizontalAccuracy >= 0, fix.horizontalAccuracy < 50, fix.speed >= 0 else { speed = nil; status = "等待有效 GPS 信号"; return }
        lastFix = fix.timestamp; speed = Int((fix.speed * 3.6).rounded()); status = "GPS 已更新"
    }
    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) { speed = nil; status = "定位暂不可用" }
}

struct HomeView: View {
    @AppStorage("dialTheme") private var selected = DialTheme.pulse.rawValue
    @StateObject private var location = SpeedLocation()
    @StateObject private var session = ProjectionSession()
    @State private var demo = true
    @State private var demoSpeed = 36.0
    @State private var showInfo = false
    @Environment(\.scenePhase) private var phase
    private var theme: DialTheme { DialTheme(rawValue: selected) ?? .pulse }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    HStack {
                        VStack(alignment: .leading, spacing: 6) { Text("让每一眼，都清晰。").font(.title2.bold()); Text("MZ MIX 2024  /  2.4 英寸").font(.caption).foregroundStyle(.secondary) }
                        Spacer()
                        Button { showInfo = true } label: { Image(systemName: "info.circle").font(.title2) }.accessibilityLabel("适配说明")
                    }
                    VStack(spacing: 16) {
                        HStack { Label(demo ? "主题预览" : "GPS 预览", systemImage: "circle.inset.filled"); Spacer(); Text("240 × 320") }.font(.caption).foregroundStyle(.secondary)
                        DialView(theme: theme, speed: demo ? Int(demoSpeed) : location.speed, demo: demo, connected: session.connection.phase == .active)
                            .clipShape(RoundedRectangle(cornerRadius: 20))
                            .overlay(RoundedRectangle(cornerRadius: 20).stroke(.white.opacity(0.15)))
                            .shadow(color: theme.accent.opacity(0.12), radius: 24)
                            .frame(maxWidth: .infinity)
                        Toggle("演示模式", isOn: $demo)
                        if demo { Slider(value: $demoSpeed, in: 0...80, step: 1).accessibilityLabel("演示速度") }
                        else { Text(location.status).font(.caption).foregroundStyle(.secondary) }
                    }.padding(20).background(Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 28))
                    Text("选择你的风格").font(.headline)
                    ForEach(DialTheme.allCases) { item in
                        Button { withAnimation(.easeInOut(duration: 0.2)) { selected = item.rawValue } } label: {
                            HStack(spacing: 14) {
                                RoundedRectangle(cornerRadius: 12).fill(item.accent).frame(width: 44, height: 44).overlay(Image(systemName: item == .daylight ? "sun.max.fill" : "bolt.fill").foregroundStyle(.black))
                                VStack(alignment: .leading, spacing: 5) { Text(item.title).font(.headline).foregroundStyle(.white); Text(item.subtitle).font(.caption).foregroundStyle(.secondary) }
                                Spacer()
                                Image(systemName: theme == item ? "checkmark.circle.fill" : "circle").foregroundStyle(theme == item ? item.accent : .gray)
                            }.padding(14).background(theme == item ? item.accent.opacity(0.09) : Color.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 18))
                        }.buttonStyle(.plain)
                    }
                    NavigationLink {
                        ConnectionView(connection: session.connection, session: session)
                    } label: {
                        HStack {
                            Image(systemName: "antenna.radiowaves.left.and.right").font(.title2)
                            VStack(alignment: .leading, spacing: 5) {
                                Text("连接车辆").font(.headline)
                                Text(session.isRunning ? session.status : "蓝牙配对 · 小屏投屏 · 连接诊断").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer(); Image(systemName: "chevron.right")
                        }.padding(18).background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 20))
                    }.accessibilityIdentifier("connectVehicle")
                    Text("独立开发 · 实验版 0.2.0").font(.caption2).foregroundStyle(.secondary).frame(maxWidth: .infinity)

                }.padding(20)
            }.background(Color(red: 0.035, green: 0.045, blue: 0.065))
                .navigationTitle("九号出行").navigationBarTitleDisplayMode(.inline)
                .onAppear { session.theme = theme }
                .onChange(of: selected) { _, _ in session.theme = theme }
                .onReceive(location.$speed) { session.speed = $0 }
                .onChange(of: session.isRunning) { _, running in
                    UIApplication.shared.isIdleTimerDisabled = running
                    if running { demo = false; location.start() }
                }
                .tint(theme == .daylight ? .cyan : theme.accent)
                .onChange(of: demo) { _, value in if value { location.stop() } else { location.start() } }
                .onChange(of: phase) { _, value in if value == .active && !demo { location.start() } else if value == .background { location.stop(); if session.isRunning { session.stop("应用进入后台，已暂停投屏") } } }
                .sheet(isPresented: $showInfo) {
                    NavigationStack { List {
                        Section("你的设备") { Text("九号 MZ MIX 2024"); Text("仪表固件 1.5.6"); Text("iOS 27 及以上 · 尚待实机验证") }
                        Section("当前版本") { Text("四套原生表盘、主题记忆、前台 GPS、蓝牙扫描和车主配对、诊断导出。"); Text("电量和电压仅在演示模式显示样例值。") }
                        Section("投屏适配") { Text("已接入本机蓝牙认证、MPEG-2 软件编码、实验性 RTP 分包和心跳。尚未完成 MZ MIX 1.5.6 实车验证；暂不支持后台投屏、车辆电量读取、跨 App 镜像和自动导航。") }
                        Section { Text("独立开发项目，与九号官方无关联。") }
                    }.navigationTitle("适配说明").toolbar { Button("完成") { showInfo = false } } }
                }
        }
    }
}
