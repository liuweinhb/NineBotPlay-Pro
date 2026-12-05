import SwiftUI

@main struct NineRideApp: App {
    var body: some Scene { WindowGroup { HomeView().preferredColorScheme(.dark) } }
}

struct HomeView: View {
    @StateObject private var settings = DialSettings()
    @StateObject private var telemetry = RideTelemetry()
    @StateObject private var session = ProjectionSession()
    @AppStorage("display.reservedTop") private var reservedTop = SmallDisplay.defaultReservedTop
    @AppStorage("display.backgroundRide") private var backgroundRide = true
    @State private var showPhotoEditor = false
    @State private var demo = true
    @State private var demoSpeed = 36.0
    @State private var showEditor = false
    @State private var showInfo = false
    @State private var showReset = false
    @Environment(\.scenePhase) private var phase
    private var preview: DialSnapshot {
        if !demo { return telemetry.snapshot }
        var sample = DialSnapshot.sample; sample.speed = Int(demoSpeed); return sample
    }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 5) {
                            Text("小屏，也有自己的个性。").font(.title3.bold())
                            Text("MZ MIX 2024  ·  240 × 320").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button { showInfo = true } label: { Image(systemName: "info.circle") }.accessibilityLabel("适配说明")
                    }
                    previewCard
                    HStack {
                        VStack(alignment: .leading, spacing: 5) {
                            Text("8 种构图，自由定义").font(.headline)
                            Text("横向滑动选择 · 每套单独保存内容").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 12) {
                            ForEach(DialTheme.allCases) { theme in
                                Button { settings.choose(theme) } label: {
                                    VStack(alignment: .leading, spacing: 9) {
                                        DialView(configuration: settings.savedConfiguration(for: theme), snapshot: .sample, reservedTop: reservedTop)
                                            .scaleEffect(0.5).frame(width: 120, height: 160).clipped().clipShape(RoundedRectangle(cornerRadius: 12))
                                            .accessibilityHidden(true)
                                        HStack(spacing: 3) {
                                            Text(theme.title).font(.caption.bold())
                                            if theme == settings.configuration.theme { Image(systemName: "checkmark.circle.fill").font(.caption) }
                                        }.foregroundStyle(theme == settings.configuration.theme ? settings.configuration.accent.color : .white)
                                    }.padding(10).background(.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 18))
                                        .overlay(RoundedRectangle(cornerRadius: 18).stroke(theme == settings.configuration.theme ? settings.configuration.accent.color : .clear, lineWidth: 1.5))
                                }.buttonStyle(.plain).accessibilityIdentifier("theme.\(theme.rawValue)")
                            }
                        }.padding(2)
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        HStack { Text("本次骑行").font(.headline); Spacer(); Text(telemetry.recording ? "记录中" : "已暂停").font(.caption).foregroundStyle(.secondary) }
                        HStack {
                            Text(telemetry.snapshot.value(.trip, custom: "") + " km").font(.title2.bold()).monospacedDigit()
                            Spacer(); Text(telemetry.snapshot.value(.duration, custom: "")).font(.title2.bold()).monospacedDigit()
                        }
                        HStack {
                            Button(telemetry.recording ? "暂停记录" : "开始 / 继续记录") {
                                if telemetry.recording { telemetry.pauseRide() }
                                else { demo = false; telemetry.startRide() }
                            }.buttonStyle(.borderedProminent).foregroundStyle(.black)
                            Spacer(); Button("清零", role: .destructive) { showReset = true }
                        }
                        Text("定位无效的路段不会估算里程。开启锁屏骑行后可在后台继续累计。").font(.caption).foregroundStyle(.secondary)
                    }.padding(18).background(.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 22))
                    Text("独立开发 · 实验版 0.4.0").font(.caption2).foregroundStyle(.secondary).frame(maxWidth: .infinity)
                }.padding(20)
            }.background(Color(red: 0.035, green: 0.045, blue: 0.065))
                .navigationTitle("九号出行").navigationBarTitleDisplayMode(.inline)
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    connectionDock.padding(.horizontal, 24).padding(.top, 10).padding(.bottom, 12)
                }
                .tint(settings.configuration.accent.color)
                .onAppear {
                    session.configuration = settings.configuration
                    session.reservedTop = reservedTop
                    if session.photoFrame == nil, let image = UIImage(contentsOfFile: photoURL.path) { session.photoFrame = image }
                    #if DEBUG
                    if ProcessInfo.processInfo.arguments.contains("--export-themes") { exportThemes() }
                    #endif
                }
                .onChange(of: settings.configuration) { _, config in
                    session.configuration = config
                    updateLocation()
                }
                .onChange(of: reservedTop) { _, value in session.reservedTop = value }
                .onChange(of: backgroundRide) { _, _ in updateLocation() }
                .onChange(of: session.source) { _, _ in updateLocation() }
                .onChange(of: telemetry.recording) { _, _ in updateLocation() }
                .onReceive(telemetry.$snapshot) { session.snapshot = $0 }
                .onChange(of: session.isRunning) { _, running in
                    if running { demo = false }
                    updateLocation()
                }
                .onChange(of: demo) { _, _ in updateLocation() }
                .onChange(of: phase) { _, value in
                    if value == .background || value == .active {
                        session.setBackground(value == .background)
                        updateLocation()
                    }
                }
                .sheet(isPresented: $showEditor) { DialEditor(settings: settings, snapshot: preview, reservedTop: reservedTop) }
                .sheet(isPresented: $showPhotoEditor) {
                    PhotoCastView(reservedTop: reservedTop) { image in
                        let area = CGRect(x: 0, y: reservedTop, width: 240, height: 320 - reservedTop)
                        guard let crop = image.cgImage?.cropping(to: area) else { return }
                        let cropped = UIImage(cgImage: crop)
                        session.photoFrame = cropped
                        if let data = cropped.jpegData(compressionQuality: 0.92) { try? data.write(to: photoURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]) }
                        session.source = .photo
                    }
                }
                .sheet(isPresented: $showInfo) { info }
                .alert("清零本次骑行？", isPresented: $showReset) {
                    Button("取消", role: .cancel) {}
                    Button("清零", role: .destructive) { telemetry.resetRide() }
                } message: { Text("将清除本次里程和累计时长，主题配置保留。") }
        }
    }
    private var photoURL: URL {
        URL.documentsDirectory.appending(path: "NineRideCastPhoto.jpg")
    }

    private func updateLocation() {
        let inputs = [settings.configuration.primary] + settings.configuration.secondary
        let usesGPS = session.source == .dashboard && inputs.contains { [.speed, .heading, .altitude].contains($0) }
        let keepRide = backgroundRide && (telemetry.recording || (session.isRunning && usesGPS))
        telemetry.setBackgroundLocation(keepRide)
        let needsLocation = keepRide || (phase != .background && (telemetry.recording || (!demo && usesGPS)))
        if needsLocation && !telemetry.enabled { telemetry.enable() }
        if !needsLocation && telemetry.enabled { telemetry.disable() }
    }

    private var connectionDock: some View {
        HStack(spacing: 0) {
            NavigationLink {
                ConnectionView(connection: session.connection, session: session)
            } label: {
                dockItem("连接车机", icon: "antenna.radiowaves.left.and.right")
            }.accessibilityIdentifier("connectVehicle")
            Divider().frame(height: 25).accessibilityHidden(true)
            NavigationLink {
                CarPlayCastView(session: session)
            } label: {
                dockItem("CarPlay", icon: "car")
            }.accessibilityIdentifier("carPlayDock")
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 10)
        .frame(maxWidth: 360)
        .modifier(DockGlass())
        .frame(maxWidth: .infinity)
    }

    private func dockItem(_ title: String, icon: String) -> some View {
        Label(title, systemImage: icon)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.primary)
            .labelStyle(.titleAndIcon)
            .frame(maxWidth: .infinity, minHeight: 55)
            .contentShape(Rectangle())
    }
    private var previewCard: some View {
        VStack(spacing: 14) {
            HStack {
                Text(settings.configuration.theme.title).font(.headline)
                Spacer(); Text(session.source == .dashboard ? (demo ? "演示预览" : "实时数据") : session.source.rawValue).font(.caption).foregroundStyle(.secondary)
            }
            Picker("小屏来源", selection: $session.source) {
                Text("主题").tag(ProjectionSource.dashboard)
                Text("照片").tag(ProjectionSource.photo)
                if session.source == .carPlay { Text("CarPlay").tag(ProjectionSource.carPlay) }
            }.pickerStyle(.segmented)
            if session.source == .dashboard {
                DialView(configuration: settings.configuration, snapshot: preview, reservedTop: reservedTop)
                    .clipShape(RoundedRectangle(cornerRadius: 18)).overlay(RoundedRectangle(cornerRadius: 18).stroke(.white.opacity(0.15)))
                    .frame(maxWidth: .infinity).accessibilityIdentifier("dialPreview")
                Button { showEditor = true } label: {
                    Label("自定义显示内容", systemImage: "slider.horizontal.3").font(.subheadline.bold()).foregroundStyle(.black).frame(maxWidth: .infinity).padding(.vertical, 5)
                }.buttonStyle(.borderedProminent).accessibilityIdentifier("editContents")
                Toggle("演示模式", isOn: $demo).font(.subheadline)
                if demo { Slider(value: $demoSpeed, in: 0...80, step: 1).accessibilityLabel("演示速度") }
                else { Text(telemetry.status).font(.caption).foregroundStyle(.secondary) }
            } else if session.source == .photo {
                if let photo = session.photoFrame {
                    Image(uiImage: SmallDisplay.compose(photo, reservedTop: reservedTop, fill: false))
                        .clipShape(.rect(cornerRadius: 14))
                }
                Button("选图与裁切", systemImage: "crop") { showPhotoEditor = true }.buttonStyle(.borderedProminent)
            } else {
                if let image = session.carPlayPreview { Image(uiImage: image).clipShape(.rect(cornerRadius: 14)) }
                Text(session.carPlayStatus).font(.footnote).foregroundStyle(.secondary)
            }
            Stepper("状态栏留白 · \(reservedTop) px", value: $reservedTop,
                    in: SmallDisplay.clearance, step: 2).font(.footnote)
            Toggle("锁屏继续骑行与 GPS", isOn: $backgroundRide).font(.footnote)
        }.padding(18).background(.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 26))
    }
    private var info: some View {
        NavigationStack {
            List {
                Section("你的设备") { Text("MZ MIX 2024 · 仪表 1.5.6"); Text("240 × 320 · 已收到实车配对和出画反馈") }
                Section("自由定义") { Text("8 套不同布局，主内容任选，副内容最多 3 项。配置按主题保存，手机预览和投屏使用同一渲染器。"); Text("手机电量和车辆电量是不同的数据源。车辆电量、总线电压和电机功率通过蓝牙读取，无有效回复时显示 —。") }
                Section("当前限制") { Text("MZ MIX 2024 / 1.5.6 已有实车出画反馈。锁屏效果取决于系统和安装容器的后台能力。强制退出 App 会结束投屏。"); Text("LiveContainer 提示数据文件夹未创建时，请在应用设置的容器中创建数据文件夹并设为默认。") }
            }.navigationTitle("关于九号出行").toolbar { Button("完成") { showInfo = false } }
        }
    }
    #if DEBUG
    @MainActor private func exportThemes() {
        let directory = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("ThemePreviews")
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            for theme in DialTheme.allCases {
                let renderer = ImageRenderer(content: DialView(configuration: .preset(theme), snapshot: .sample)); renderer.scale = 3
                guard let png = renderer.uiImage?.pngData() else { continue }
                try png.write(to: directory.appendingPathComponent(theme.rawValue + ".png"))
                var alternate = DialConfiguration.preset(theme); alternate.primary = .custom; alternate.customText = "骑行自由探索城市边界"; alternate.secondary = [.vehicleBattery, .voltage, .power]
                let stress = ImageRenderer(content: DialView(configuration: alternate, snapshot: DialSnapshot())); stress.scale = 3
                try stress.uiImage?.pngData()?.write(to: directory.appendingPathComponent(theme.rawValue + "-unknown.png"))
            }
        } catch { print("Theme export failed: \(error)") }
    }
    #endif
}

struct DialEditor: View {
    @ObservedObject var settings: DialSettings
    let snapshot: DialSnapshot
    let reservedTop: Int
    @Environment(\.dismiss) private var dismiss
    @State private var confirmReset = false
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack { Spacer(); DialView(configuration: settings.configuration, snapshot: snapshot, reservedTop: reservedTop).clipShape(RoundedRectangle(cornerRadius: 14)); Spacer() }
                        .listRowBackground(Color.clear).accessibilityHidden(true)
                }
                Section("主显示内容") {
                    Picker("主内容", selection: Binding(get: { settings.configuration.primary }, set: { settings.setPrimary($0) })) {
                        ForEach(DialField.allCases) { field in Text(field.title + (field.usesVehicleData ? " · 车辆" : "")).tag(field) }
                    }.pickerStyle(.navigationLink).accessibilityIdentifier("primaryPicker")
                    Text(settings.configuration.primary.source).font(.caption).foregroundStyle(.secondary)
                }
                Section {
                    ForEach(Array(settings.configuration.secondary.enumerated()), id: \.element) { index, field in
                        HStack {
                            Text("\(index + 1)").font(.caption.monospaced()).foregroundStyle(.secondary)
                            Text(field.title).font(.subheadline)
                            Spacer()
                            Button { settings.move(field, by: -1) } label: { Image(systemName: "arrow.up") }.disabled(index == 0).accessibilityLabel("上移" + field.title)
                            Button { settings.move(field, by: 1) } label: { Image(systemName: "arrow.down") }.disabled(index == settings.configuration.secondary.count - 1).accessibilityLabel("下移" + field.title)
                            Button(role: .destructive) { settings.toggle(field) } label: { Image(systemName: "minus.circle") }.accessibilityLabel("移除" + field.title)
                        }.buttonStyle(.borderless)
                    }
                    if settings.configuration.secondary.isEmpty { Text("仅显示主内容").foregroundStyle(.secondary) }
                    Menu {
                        ForEach(DialField.allCases.filter { $0 != settings.configuration.primary && !settings.configuration.secondary.contains($0) }) { field in
                            Button(field.title + (field.usesVehicleData ? " · 车辆" : "")) { settings.toggle(field) }
                        }
                    } label: { Label("添加副信息", systemImage: "plus.circle") }
                        .disabled(settings.configuration.secondary.count >= 3).accessibilityIdentifier("addField")
                } header: { Text("副信息 · \(settings.configuration.secondary.count)/3") }
                footer: { Text("顺序决定画面上的位置。双区布局会突出第一项副信息；四宫格按顺序排布。") }
                Section("文字与色彩") {
                    if settings.configuration.primary == .custom || settings.configuration.secondary.contains(.custom) {
                        TextField("自定义文字", text: Binding(get: { settings.configuration.customText }, set: { settings.configuration.customText = String($0.replacingOccurrences(of: "\n", with: " ").prefix(12)) }))
                            .accessibilityIdentifier("customText")
                        Text("最多 12 个字符").font(.caption).foregroundStyle(.secondary)
                    }
                    Toggle("显示项目名称", isOn: $settings.configuration.showLabels)
                    Picker("强调色", selection: $settings.configuration.accent) { ForEach(DialAccent.allCases) { Text($0.title).tag($0) } }
                }
                Section {
                    Text("修改立即保存到当前主题，投屏时同步生效。灰色 — 表示数据不可用，不会填入演示值。").font(.caption).foregroundStyle(.secondary)
                    Button("恢复此主题默认配置", role: .destructive) { confirmReset = true }
                }
            }.navigationTitle("自定义显示").navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("完成") { dismiss() }.accessibilityIdentifier("finishEditing") }
                .tint(settings.configuration.accent.color)
                .confirmationDialog("恢复当前主题默认配置？", isPresented: $confirmReset, titleVisibility: .visible) {
                    Button("恢复默认", role: .destructive) { settings.reset() }
                }
        }
    }
}

/// Native Liquid Glass on iOS 26+, with a material fallback for older systems.
private struct DockGlass: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.glassEffect(.regular.interactive(), in: Capsule())
        } else {
            content
                .background {
                    if reduceTransparency { Capsule().fill(Color(white: 0.16)) }
                    else { Capsule().fill(.ultraThinMaterial) }
                }
                .overlay(Capsule().strokeBorder(.white.opacity(0.18), lineWidth: 0.5))
                .shadow(color: .black.opacity(0.2), radius: 12, y: 6)
        }
    }
}
