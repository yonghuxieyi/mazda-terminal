import SwiftUI
import UIKit

/// 控制页：一级卡片（标题+当前状态）点进二级页改，危险操作红卡置底。
/// 系统 Form insetGrouped + 原生导航推入（R02/R17，未真机验）。
struct ControlView: View {
    @EnvironmentObject private var state: AppState

    @State private var hotspotSSID = ""
    @State private var hotspotPassword = ""
    @State private var channel = "149"
    @State private var returnIcon = "Mazda"
    @State private var dpi = "std"
    @State private var darkMode = "false"
    @State private var aaConfirm = false
    /// 连接模式开关乐观显示（1.8）：拨开先亮，失败/取消回弹；
    /// 成功后等 refresh 判定跟上再清（真机切换未实测）。
    @State private var modeOverride: ConnectionMode?
    @State private var modeMessage: String?
    @State private var modeSwitching = false
    @State private var showHotspotPassword = false
    @State private var cameraOn = false
    @State private var videoAddress = ""
    @State private var screenshot: UIImage?
    @State private var showScreenshot = false
    @State private var dangerConfirm: DangerAction?
    @State private var formMessage: String?

    enum DangerAction: Identifiable {
        case restartWireless, disableHotspot, safeReboot
        var id: String { "\(self)" }
        var title: String {
            switch self {
            case .restartWireless: return "重启无线双模"
            case .disableHotspot: return "有线优先自动接管"
            case .safeReboot: return "安全重启车机"
            }
        }
        var consequence: String {
            switch self {
            case .restartWireless:
                return "投屏会短暂断开，无线双模服务重启后自动恢复。确定继续？"
            case .disableHotspot:
                return "插线时有线自动接管投屏（v1.50 插线策略）。"
                     + "可在控制台改回无线中插线仅充电。确定继续？"
            case .safeReboot:
                return "整机重启，热点暂时消失，投屏断开，重启完成后自动恢复。确定继续？"
            }
        }
        var consoleAction: ConsoleAction {
            switch self {
            case .restartWireless: return .resetWireless
            case .disableHotspot: return .usbPolicySet
            case .safeReboot: return .reboot
            }
        }
        var consoleParams: [String: String] {
            switch self {
            case .disableHotspot: return ["policy": "wired_first"]
            default: return [:]
            }
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    NavigationLink { modePage } label: {
                        CardRow(symbol: "dot.radiowaves.left.and.right",
                                title: "连接模式",
                                status: state.snapshot.connectionMode?.label
                                    ?? "未知")
                    }
                    NavigationLink { hotspotPage } label: {
                        CardRow(symbol: "wifi", title: "车机热点",
                                status: state.snapshot.hotspotSSID ?? "未知",
                                tint: .blue)
                    }
                    NavigationLink { hudPage } label: {
                        CardRow(symbol: "arrow.triangle.turn.up.right.diamond",
                                title: "HUD",
                                status: state.snapshot.hudEnabled == true
                                    ? "HUD 开" : "HUD 关",
                                tint: .indigo)
                    }
                    NavigationLink { popupPage } label: {
                        CardRow(symbol: "bell.slash",
                                title: "去弹窗",
                                status: state.snapshot.popupBlockEnabled == true
                                    ? "已启用" : "未启用",
                                tint: .orange)
                    }
                    NavigationLink { uiPage } label: {
                        CardRow(symbol: "rectangle.on.rectangle",
                                title: "CarPlay 界面",
                                status: returnIcon == "Mazda" ? "Mazda 图标"
                                    : "DesaySV 图标",
                                tint: .purple)
                    }
                    NavigationLink { picturePage } label: {
                        CardRow(symbol: "video", title: "画面",
                                status: "", tint: .teal)
                    }
                    NavigationLink { debugPage } label: {
                        CardRow(symbol: "wrench.and.screwdriver",
                                title: "调试通道",
                                status: debugStatus, tint: .gray)
                    }
                    // 召唤配置中心入口放控制页（1.6 清单 5）：
                    // 只配地址/配对码，开关在首页贴纸与终端行。
                    NavigationLink { SummonConfigView() } label: {
                        HStack(spacing: Space.m) {
                            XiaohuiAvatar(
                                connected: RelayClient.shared.connected)
                            Text("召唤小慧配置").foregroundStyle(.primary)
                            Spacer(minLength: Space.s)
                            Text(RelayClient.shared.connected
                                 ? "已连接" : "未连接")
                                .foregroundStyle(.secondary)
                        }
                        .contentShape(Rectangle())
                    }
                }
                // 危险动作组（1.6 追加）：白色分组卡+红字行，
                // 去粉红底与警告三角；点按弹标准确认弹窗，
                // 危险按钮红色+取消，确认才执行（R21/R22）。
                Section {
                    dangerRow(.restartWireless)
                    dangerRow(.disableHotspot)
                    dangerRow(.safeReboot)
                }
            }
            .navigationTitle("控制")
            .tabBarClearance()
            .refreshable { await state.refresh() }
            .onAppear {
                if hotspotSSID.isEmpty {
                    hotspotSSID = state.snapshot.hotspotSSID ?? ""
                }
                if hotspotPassword.isEmpty {
                    hotspotPassword = KeychainStore.load(
                        account: KeychainAccount.hotspotPassword) ?? ""
                }
            }
            .confirmationDialog(dangerConfirm?.title ?? "",
                                isPresented: dangerPresented,
                                titleVisibility: .visible) {
                if let action = dangerConfirm {
                    Button(action.title, role: .destructive) {
                        Task {
                            await state.perform {
                                try await state.api.action(action.consoleAction,
                                                          params: action.consoleParams)
                            }
                            await state.refresh()
                        }
                    }
                }
                Button("取消", role: .cancel) { dangerConfirm = nil }
            } message: {
                Text(dangerConfirm?.consequence ?? "")
            }
            .confirmationDialog("切换到 Android Auto？",
                                isPresented: $aaConfirm,
                                titleVisibility: .visible) {
                Button("切换", role: .destructive) {
                    switchMode(.androidAuto) {
                        _ = try await state.api.switchAndroidLink(toAA: true)
                    }
                }
                Button("取消", role: .cancel) { modeOverride = nil }
            } message: {
                Text("会停 CarLife 服务并持久化为 AA 模式，大概率仅有线 AA。可在本页切回 CarLife。")
            }
            .onChange(of: aaConfirm) { _, shown in
                // 下滑关掉确认弹窗等同取消：开关回弹（1.8）。
                if !shown, !modeSwitching, modeOverride == .androidAuto,
                   state.snapshot.connectionMode != .androidAuto {
                    modeOverride = nil
                }
            }
            .sheet(isPresented: $showScreenshot) {
                ScreenshotSheet(image: screenshot)
            }
        }
    }

    private var debugStatus: String {
        var on: [String] = []
        if state.snapshot.adbEnabled == true { on.append("无线调试") }
        if state.snapshot.sshEnabled == true { on.append("SSH") }
        if state.snapshot.telnetEnabled == true { on.append("Telnet") }
        return on.isEmpty ? "全关" : on.joined(separator: " · ")
    }

    private var dangerPresented: Binding<Bool> {
        Binding(get: { dangerConfirm != nil },
                set: { if !$0 { dangerConfirm = nil } })
    }

    private func switchBinding(
        get: @escaping () -> Bool, key: String,
        apply: @escaping (inout VehicleSnapshot, Bool) -> Void)
        -> Binding<Bool> {
        Binding(get: get, set: { newValue in
            Task {
                await state.setSwitch(key: key, enabled: newValue, apply: apply)
            }
        })
    }

    // MARK: - 二级页

    /// 连接模式三项开关（1.8 老板定，取代 1.7 单选打勾）：
    /// 无线双模/Android Auto/CarLife 三行各带苹果标准开关，
    /// 只开一个，拨开哪个切哪个、其余自动关，文字黑色；
    /// 当前开关拨关不生效回弹；切 Android Auto 先弹标准确认，
    /// 取消开关回弹；切换失败开关回弹并在页脚明说。
    /// 判定见 VehicleSnapshot.connectionMode（未实测）。
    /// 动作映射沿用 1.7：无线双模=mode_wireless（action 白名单）；
    /// Android Auto/CarLife 经车机侧脚本切换
    /// android_aa/android_carlife（不在白名单，未实测）。
    /// Toggle 标准开关行（apple-hig-components.md toggles，R02），
    /// 未真机验（R28）。
    private var effectiveMode: ConnectionMode? {
        modeOverride ?? state.snapshot.connectionMode
    }

    private var modePage: some View {
        Form {
            Section {
                ForEach(ConnectionMode.allCases) { mode in
                    Toggle(isOn: modeBinding(mode)) {
                        Text(mode.label).foregroundStyle(.primary)
                    }
                    .disabled(modeSwitching)
                    .accessibilityValue(effectiveMode == mode ? "开" : "关")
                }
            } footer: {
                if let modeMessage {
                    Text(modeMessage).foregroundStyle(.red)
                }
            }
        }
        .navigationTitle("连接模式")
        .navigationBarTitleDisplayMode(.inline)
        .tabBarClearance()
        .task { await state.refresh() }
    }

    private func modeBinding(_ mode: ConnectionMode) -> Binding<Bool> {
        Binding(get: { effectiveMode == mode }, set: { on in
            // 当前开关拨关不生效：不改状态，开关自动回弹。
            guard on, effectiveMode != mode, !modeSwitching else { return }
            selectMode(mode)
        })
    }

    private func selectMode(_ mode: ConnectionMode) {
        modeMessage = nil
        modeOverride = mode // 乐观亮起，其余自动关
        switch mode {
        case .androidAuto:
            aaConfirm = true // 标准确认弹窗在控制页根部，取消回弹
        case .wirelessDual:
            switchMode(mode) { _ = try await state.api.setLinkPolicy("apple_first") }
        case .carLife:
            switchMode(mode) {
                _ = try await state.api.switchAndroidLink(toAA: false)
            }
        }
    }

    private func switchMode(_ mode: ConnectionMode,
                            _ action: @escaping () async throws -> Void) {
        modeSwitching = true
        Task {
            await state.perform(action)
            let failure = state.lastError
            modeSwitching = false
            if let failure {
                modeOverride = nil // 回弹到切换前
                modeMessage = "切换到\(mode.label)失败：\(failure)"
            } else {
                await state.refresh()
                if state.snapshot.connectionMode == mode {
                    modeOverride = nil
                }
                // 判定还没跟上时保留乐观开关，真机未实测（R28）。
            }
        }
    }

    /// 车机热点（1.7 老板定）：打开预填现行名称/密码/信道，
    /// 密码右边眼睛点按显隐。现行值运行时从车机读，
    /// 不硬编码、不入仓；保存流程保持原 wifi_save。
    /// text-fields 带标签表单行（R02），眼睛命中区 44pt（R07），未真机验。
    private var hotspotPage: some View {
        Form {
            Section {
                TextField("热点名称", text: $hotspotSSID)
                    .autocorrectionDisabled()
                HStack(spacing: Space.s) {
                    if showHotspotPassword {
                        TextField("热点密码（至少 8 位）",
                                  text: $hotspotPassword)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                    } else {
                        SecureField("热点密码（至少 8 位）",
                                    text: $hotspotPassword)
                    }
                    Button {
                        showHotspotPassword.toggle()
                    } label: {
                        Image(systemName: showHotspotPassword
                              ? "eye.slash" : "eye")
                            .foregroundStyle(.secondary)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(showHotspotPassword
                                        ? "隐藏密码" : "显示密码")
                }
                Picker("无线信道", selection: $channel) {
                    Text("5GHz 信道 149").tag("149")
                    Text("5GHz 信道 157").tag("157")
                    Text("2.4GHz 信道 6").tag("6")
                }
                if let formMessage {
                    Text(formMessage).font(.footnote).foregroundStyle(.secondary)
                }
                Button { saveHotspot() } label: {
                    CenteredActionLabel(title: "保存并重启热点")
                }
            }
        }
        .navigationTitle("车机热点")
        .navigationBarTitleDisplayMode(.inline)
        .tabBarClearance()
        .keyboardDismissable()
        .task {
            // 预填现行值；连不上保留钥匙串旧值并明说，不冒充现行
            do {
                let cfg = try await state.api.fetchHotspotConfig()
                if !cfg.ssid.isEmpty { hotspotSSID = cfg.ssid }
                if !cfg.password.isEmpty { hotspotPassword = cfg.password }
                if ["149", "157", "6"].contains(cfg.channel) {
                    channel = cfg.channel
                }
                formMessage = nil
            } catch {
                formMessage = "没连上车机，下面是上次保存的值"
            }
        }
    }

    private func saveHotspot() {
        let ssid = hotspotSSID.trimmingCharacters(in: .whitespaces)
        guard !ssid.isEmpty else { formMessage = "热点名称不能为空"; return }
        guard hotspotPassword.count >= 8 else {
            formMessage = "热点密码至少 8 位"; return
        }
        formMessage = nil
        KeychainStore.save(hotspotPassword,
                           account: KeychainAccount.hotspotPassword)
        Task {
            await state.perform {
                try await state.api.saveHotspot(ssid: ssid,
                                                password: hotspotPassword,
                                                channel: channel)
            }
        }
    }

    private var hudPage: some View {
        Form {
            Section("HUD") {
                Toggle("CarPlay HUD", isOn: switchBinding(
                    get: { state.snapshot.hudEnabled ?? false },
                    key: "hud") { $0.hudEnabled = $1 })
                Button {
                    Task {
                        await state.perform {
                            try await state.api.sendHUDTestSignal()
                        }
                    }
                } label: {
                    HStack {
                        Text("测试 HUD 信号").foregroundStyle(.primary)
                        Spacer()
                        Text("右转 500m").foregroundStyle(.secondary)
                    }
                }
            }
        }
        .navigationTitle("HUD")
        .navigationBarTitleDisplayMode(.inline)
        .tabBarClearance()
    }

    /// 去弹窗独立成组（1.6 清单 2）：自己一级入口自己一页，
    /// 不混 HUD 二级菜单。
    private var popupPage: some View {
        Form {
            Section {
                Toggle("去开机 / 资讯弹窗", isOn: switchBinding(
                    get: { state.snapshot.popupBlockEnabled ?? false },
                    key: "popup-block") { $0.popupBlockEnabled = $1 })
            }
        }
        .navigationTitle("去弹窗")
        .navigationBarTitleDisplayMode(.inline)
        .tabBarClearance()
    }

    private var uiPage: some View {
        Form {
            Section {
                Picker("原车返回图标", selection: $returnIcon) {
                    Text("Mazda").tag("Mazda")
                    Text("DesaySV").tag("DesaySV")
                }
                Picker("屏幕缩放 / DPI", selection: $dpi) {
                    Text("标准原厂 154x86mm").tag("std")
                    Text("高清大视野 210x126mm").tag("hd")
                    Text("放大易触控 128x72mm").tag("big")
                }
                Picker("默认深色模式", selection: $darkMode) {
                    Text("跟随自动").tag("false")
                    Text("默认深色").tag("true")
                }
                Button {
                    Task {
                        await state.perform {
                            try await state.api.saveCarPlayUI(
                                icon: returnIcon, dpi: dpi, night: darkMode)
                        }
                    }
                } label: {
                    CenteredActionLabel(title: "保存配置（重启生效）")
                }
            }
        }
        .navigationTitle("CarPlay 界面")
        .navigationBarTitleDisplayMode(.inline)
        .tabBarClearance()
    }

    /// 画面页左对齐重做（1.7 老板定）：摄像头开/关合成一行开关，
    /// 车机截图左对齐一行，视频地址一行、播放/停止各一行左对齐；
    /// 功能全保留，删居中蓝字。摄像头无状态查询接口，开关初始
    /// 关、拨动发 camera_open/close，失败回滚（未实测）。
    /// lists-and-tables 左对齐行+Toggle（R02），未真机验。
    private var picturePage: some View {
        Form {
            Section {
                Toggle("摄像头画面", isOn: cameraBinding)
                leftActionRow("车机截图") {
                    Task {
                        await state.perform {
                            let data = try await state.api.fetchScreenshot()
                            screenshot = UIImage(data: data)
                            showScreenshot = screenshot != nil
                        }
                    }
                }
            }
            Section("视频播放") {
                TextField("http/https/rtsp 地址或本地路径", text: $videoAddress)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                leftActionRow("播放") {
                    Task {
                        await state.perform {
                            _ = try await state.api.playVideo(
                                address: videoAddress)
                        }
                    }
                }
                leftActionRow("停止") {
                    Task {
                        await state.perform {
                            _ = try await state.api.stopVideo()
                        }
                    }
                }
            }
        }
        .navigationTitle("画面")
        .navigationBarTitleDisplayMode(.inline)
        .tabBarClearance()
        .keyboardDismissable()
    }

    private var cameraBinding: Binding<Bool> {
        Binding(get: { cameraOn }, set: { on in
            cameraOn = on
            Task {
                do {
                    throw ConsoleError.server(
                        "v1.50 控制台已取消摄像头开关")
                    state.isOnline = true
                    state.lastError = nil
                } catch {
                    cameraOn = !on // 失败回滚，不冒充已开/已关
                    state.isOnline = false
                    state.lastError = (error as? LocalizedError)?
                        .errorDescription ?? error.localizedDescription
                }
            }
        })
    }

    /// 左对齐动作行（与连接模式单选同款行结构，R02）。
    private func leftActionRow(_ title: String,
                               action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
        }
    }

    private var debugPage: some View {
        Form {
            Section {
                Toggle(isOn: switchBinding(
                    get: { state.snapshot.adbEnabled ?? false },
                    key: "adb") { $0.adbEnabled = $1 }) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("无线调试")
                        Text("ADB · 5555").font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Toggle("SSH（22）", isOn: switchBinding(
                    get: { state.snapshot.sshEnabled ?? false },
                    key: "ssh") { $0.sshEnabled = $1 })
                Toggle("Telnet（23）", isOn: switchBinding(
                    get: { state.snapshot.telnetEnabled ?? false },
                    key: "telnet") { $0.telnetEnabled = $1 })
            }
        }
        .navigationTitle("调试通道")
        .navigationBarTitleDisplayMode(.inline)
        .tabBarClearance()
    }

    private func dangerRow(_ action: DangerAction) -> some View {
        Button(role: .destructive) {
            dangerConfirm = action
        } label: {
            Text(action.title)
                .foregroundStyle(Color.red)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
        }
    }
}
