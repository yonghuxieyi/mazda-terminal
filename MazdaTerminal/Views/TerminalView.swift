import SwiftUI
import UIKit

/// 终端页：命令输入+输出（15 秒超时）、小慧连接状态、操作记录。
/// 待批准走根视图苹果标准系统弹窗（1.9），本页不自绘批准卡。
struct TerminalView: View {
    @EnvironmentObject private var state: AppState

    @State private var command = ""
    @State private var output = ""
    @State private var isRunning = false
    @State private var recordsExpanded = false
    @State private var chatInput = ""
    @StateObject private var logStore = LogStore()
    @ObservedObject private var relay = RelayClient.shared

    var body: some View {
        NavigationStack {
            // 内容栏：系统 Form = insetGrouped 圆角分组列表（苹果标准，
            // R02 优先系统组件 / R17 间距阶梯，未真机验观感）。
            Form {
                // 召唤遛狗行（2.0 第 4 条，老板定去开关形式）：
                // 未召唤灰静待左、连上彩色浮动、操作时牵狗
                // 行内来回跑转身；点整行开关召唤（触控整行
                // ≥44 R07）。动效传达状态不只靠颜色，配文字
                // 状态；减弱动态时停跑只留文字（foundations/
                // motion.md R11）。未真机验。
                Section {
                    Button {
                        hapticTick()
                        relay.appState = state
                        relay.toggle()
                    } label: {
                        SummonDogRow(relay: relay)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("召唤小慧")
                    .accessibilityValue(relay.connected
                        ? (relay.isOperating ? "操作中" : "已连接")
                        : "未连接")
                    .accessibilityHint("点按开关召唤")
                }

                // 小慧操作记录（2.0 第 5/6 条）：顺序提到最上；
                // 默认整栏 300（标题行约 60+内容 240 可滑动），
                // 展开整栏 620（内容 560），长按复制。
                Section {
                    VStack(alignment: .leading, spacing: Space.s) {
                        HStack {
                            Text("小慧操作记录")
                                .font(.headline)
                            if relay.noApproval {
                                Text("免批准")
                                    .font(.caption2)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.orange.opacity(0.2),
                                                in: Capsule())
                                    .foregroundStyle(.orange)
                            }
                            Spacer()
                            Button(recordsExpanded ? "收起" : "展开") {
                                withAnimation { recordsExpanded.toggle() }
                            }
                            .font(.subheadline)
                        }
                        .frame(height: 44)
                        ScrollView {
                            LazyVStack(alignment: .leading,
                                       spacing: Space.s) {
                                if state.operations.isEmpty {
                                    Text(state.isOnline ? "暂无记录"
                                         : "离线，连上车机后显示")
                                        .foregroundStyle(.secondary)
                                } else {
                                    ForEach(state.operations) { record in
                                        HStack(alignment: .top) {
                                            VStack(alignment: .leading,
                                                   spacing: Space.xs) {
                                                Text(chineseCommandName(
                                                    record.title))
                                                Text(record.detail)
                                                    .font(.footnote)
                                                    .foregroundStyle(
                                                        .secondary)
                                            }
                                            Spacer()
                                            Text(record.timeText)
                                                .font(.footnote)
                                                .foregroundStyle(.secondary)
                                        }
                                        .contextMenu {
                                            Button {
                                                UIPasteboard.general.string =
                                                    chineseCommandName(
                                                        record.title)
                                                    + " " + record.detail
                                            } label: {
                                                Label("复制",
                                                      systemImage:
                                                        "doc.on.doc")
                                            }
                                        }
                                    }
                                }
                            }
                            .frame(maxWidth: .infinity,
                                   alignment: .leading)
                        }
                        .frame(height: recordsExpanded ? 560 : 240)
                    }
                }

                // 跟小慧说话（2.0 第 3 条）：经中转 chat_message
                // 收发，不用切出 APP 回消息。最小闭环：文字
                // 收发+本地气泡列表；小慧不在时消息发出无回音，
                // 状态行明说。未真机验。
                Section("跟小慧说话") {
                    if relay.chatMessages.isEmpty {
                        Text(relay.connected
                             ? "有事在这儿跟我说，我操作完也在儿汇报。"
                             : "先召唤连上，再跟我说话。")
                            .foregroundStyle(.secondary)
                            .font(.subheadline)
                    } else {
                        ScrollViewReader { proxy in
                            ScrollView {
                                LazyVStack(alignment: .leading,
                                           spacing: Space.s) {
                                    ForEach(relay.chatMessages) { msg in
                                        HStack {
                                            if msg.fromXiaohui {
                                                XiaohuiAvatar(
                                                    connected: true,
                                                    size: 24)
                                            } else {
                                                Spacer()
                                            }
                                            Text(msg.text)
                                                .padding(.horizontal, 10)
                                                .padding(.vertical, 6)
                                                .background(
                                                    msg.fromXiaohui
                                                        ? Color.secondary
                                                            .opacity(0.15)
                                                        : Color.blue
                                                            .opacity(0.85),
                                                    in: RoundedRectangle(
                                                        cornerRadius: 14))
                                                .foregroundStyle(
                                                    msg.fromXiaohui
                                                        ? Color.primary
                                                        : Color.white)
                                            if !msg.fromXiaohui {
                                                Text(msg.timeText)
                                                    .font(.caption2)
                                                    .foregroundStyle(
                                                        .secondary)
                                            }
                                        }
                                        .id(msg.id)
                                    }
                                }
                            }
                            .frame(maxHeight: 220)
                            .onChange(of: relay.chatMessages.count) {
                                if let last = relay.chatMessages.last {
                                    withAnimation {
                                        proxy.scrollTo(last.id,
                                                       anchor: .bottom)
                                    }
                                }
                            }
                        }
                    }
                    HStack(spacing: Space.s) {
                        TextField("跟小慧说…", text: $chatInput)
                            .submitLabel(.send)
                            .onSubmit { sendChat() }
                        Button("发送") { sendChat() }
                            .disabled(!relay.connected
                                      || chatInput.trimmingCharacters(
                                            in: .whitespaces).isEmpty)
                    }
                }

                // 终端（老板 2026-12-31 定）：输入框苹果标准样式、
                // 执行为 prominent 真按钮（buttons.md 主按钮 filled，
                // 触控 ≥44 R07）、结果框在输入框下始终显示可滚动可复制。
                Section("终端") {
                    TextField("输入命令", text: $command)
                        .font(.system(.body, design: .monospaced))
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .submitLabel(.go)
                        .onSubmit { run() }
                    Button { run() } label: {
                        HStack(spacing: Space.s) {
                            if isRunning { ProgressView() }
                            CenteredActionLabel(
                                title: isRunning ? "执行中…"
                                    : state.isOnline ? "执行"
                                    : "离线，无法执行")
                        }
                    }
                    .disabled(isRunning || !state.isOnline
                              || command.trimmingCharacters(
                                    in: .whitespaces).isEmpty)
                    if !output.isEmpty {
                        ScrollView {
                            Text(output)
                                .font(.system(.caption, design: .monospaced))
                                .frame(maxWidth: .infinity,
                                       alignment: .leading)
                                .textSelection(.enabled)
                        }
                        .frame(maxHeight: 220)
                        Button {
                            UIPasteboard.general.string = output
                        } label: {
                            CenteredActionLabel(title: "复制输出")
                        }
                    }
                }

                // 实时日志放最后（2.0 第 5 条顺序）
                LogSection(store: logStore)
            }
            .navigationTitle("终端")
            .tabBarClearance()
            .refreshable {
                await state.loadTerminalLists()
                await logStore.load(api: state.api)
            }
            .task { await state.loadTerminalLists() }
            .keyboardDismissable()
            .onAppear { relay.appState = state }
        }
    }

    private func sendChat() {
        relay.sendChat(chatInput)
        chatInput = ""
    }

    private func run() {
        let cmd = command.trimmingCharacters(in: .whitespaces)
        guard !cmd.isEmpty else { return }
        isRunning = true
        output += (output.isEmpty ? "" : "\n") + "$ " + cmd + "\n"
        Task {
            do {
                let result = try await state.api.exec(cmd) // POST /api/exec 原始命令体，服务端 15 秒超时
                output += result
                if !result.hasSuffix("\n") { output += "\n" }
            } catch {
                output += ((error as? LocalizedError)?.errorDescription
                           ?? error.localizedDescription) + "\n"
            }
            command = ""
            isRunning = false
        }
    }

}

/// 召唤小慧配置中心（1.6 清单 5）：入口在控制页，只配中转
/// 地址+配对码；删未连接状态卡和召唤按钮，开关在首页贴纸
/// 与终端行。带标签表单行（lists-and-tables，R02），未真机验。
struct SummonConfigView: View {
    @EnvironmentObject private var state: AppState
    @ObservedObject private var relay = RelayClient.shared

    private var relayURLBinding: Binding<String> {
        Binding(get: { relay.relayURL }, set: { relay.relayURL = $0 })
    }
    private var pairingBinding: Binding<String> {
        Binding(get: { relay.pairingCode }, set: { relay.pairingCode = $0 })
    }

    var body: some View {
        Form {
            Section {
                HStack(spacing: Space.m) {
                    Text("中转地址")
                    TextField("wss://…", text: relayURLBinding)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .keyboardType(.URL)
                        .multilineTextAlignment(.trailing)
                        .disabled(relay.connected)
                }
                HStack(spacing: Space.m) {
                    Text("配对码")
                    SecureField("请输入配对码", text: pairingBinding)
                        .multilineTextAlignment(.trailing)
                        .disabled(relay.connected)
                }
            } footer: {
                Text(relay.connected
                     ? "已连接，断开后可改配置。"
                     : "填好后回首页点小慧贴纸，或在终端页点召唤行。")
            }
            // 2.0 第 1/2 条开关：系统 Toggle 即时生效、整行可点
            // （components/toggles.md）；状态文字不只靠颜色。
            Section {
                Toggle(isOn: Binding(
                    get: { relay.keepAliveEnabled },
                    set: { relay.keepAliveEnabled = $0 })) {
                    VStack(alignment: .leading, spacing: Space.xs) {
                        Text("后台保活")
                        Text("切后台、来电话、锁屏召唤不断")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                Toggle(isOn: Binding(
                    get: { relay.noApproval },
                    set: { relay.noApproval = $0 })) {
                    VStack(alignment: .leading, spacing: Space.xs) {
                        Text("免批准")
                        Text("拨开后小慧改动/危险命令不弹窗直接执行，记录全留痕")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("召唤行为")
            } footer: {
                Text(relay.noApproval
                     ? "免批准已开：拿到配对码的人能直接操车机，开关在你手里。"
                     : "免批准关着：改动和危险命令会弹批准窗。")
            }
        }
        .navigationTitle("召唤小慧配置")
        .navigationBarTitleDisplayMode(.inline)
        .tabBarClearance()
        .keyboardDismissable()
        .onAppear { relay.appState = state }
    }
}

/// 召唤遛狗行（2.0 第 4 条）：小慧牵小狗。
/// 未召唤：灰、静待左边；连上待命：彩色轻轻浮动；
/// 操作中：牵狗行内来回跑、到头转身。状态文字在右侧
/// 明说，不只靠动画/颜色（foundations/motion.md、
/// color.md 不用颜色单独传达）。减弱动态时停跑。
struct SummonDogRow: View {
    @ObservedObject var relay: RelayClient
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var runPhase = false
    @State private var floatPhase = false

    var body: some View {
        GeometryReader { geo in
            let travel = max(0, geo.size.width - 150)
            HStack(spacing: Space.s) {
                HStack(spacing: 2) {
                    XiaohuiAvatar(connected: relay.connected, size: 40)
                    Image(systemName: "dog.fill")
                        .font(.system(size: 20))
                        .foregroundStyle(relay.connected
                            ? Color.brown : Color.secondary)
                        .saturation(relay.connected ? 1 : 0.3)
                }
                .scaleEffect(x: (relay.isOperating && runPhase
                                 && !reduceMotion) ? -1 : 1)
                .offset(x: relay.isOperating && !reduceMotion
                        ? (runPhase ? travel : 0) : 0,
                        y: relay.connected && !relay.isOperating
                           && !reduceMotion
                           ? (floatPhase ? -3 : 3) : 0)
                Spacer()
                VStack(alignment: .trailing, spacing: Space.xs) {
                    Text("召唤小慧")
                        .foregroundStyle(relay.connected
                            ? Color.green : Color.secondary)
                    Text(statusLabel)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if relay.noApproval {
                        Text("免批准")
                            .font(.caption2)
                            .foregroundStyle(.orange)
                    }
                }
            }
            .frame(height: 56)
        }
        .frame(height: 56)
        .onAppear { syncAnimation() }
        .onChange(of: relay.isOperating) { syncAnimation() }
        .onChange(of: relay.connected) { syncAnimation() }
    }

    private var statusLabel: String {
        if relay.isOperating { return "操作中…" }
        if relay.connected { return "已连接" }
        return relay.wantConnected ? "连接中…" : "未召唤，点我"
    }

    private func syncAnimation() {
        if relay.isOperating, !reduceMotion {
            withAnimation(.easeInOut(duration: 1.6)
                .repeatForever(autoreverses: true)) {
                runPhase = true
            }
        } else {
            withAnimation(.easeInOut(duration: 0.3)) {
                runPhase = false
            }
            if relay.connected, !reduceMotion {
                withAnimation(.easeInOut(duration: 1.2)
                    .repeatForever(autoreverses: true)) {
                    floatPhase = true
                }
            }
        }
    }
}
