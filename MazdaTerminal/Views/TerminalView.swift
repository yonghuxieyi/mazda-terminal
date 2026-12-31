import SwiftUI
import UIKit

/// 终端页：命令输入+输出（15 秒超时）、小慧连接状态、
/// 操作记录、待批准卡（批准/拒绝）。
struct TerminalView: View {
    @EnvironmentObject private var state: AppState

    @State private var command = ""
    @State private var output = ""
    @State private var isRunning = false
    @State private var recordsExpanded = false
    @StateObject private var logStore = LogStore()
    @ObservedObject private var relay = RelayClient.shared

    var body: some View {
        NavigationStack {
            // 内容栏：系统 Form = insetGrouped 圆角分组列表（苹果标准，
            // R02 优先系统组件 / R17 间距阶梯，未真机验观感）。
            Form {
                // 召唤开关行（1.6 清单 6/11）：删顶部未连接卡，
                // 卡通头像+召唤小慧+标准开关，拨动带震动；
                // 连上字与图标变绿，未连灰色。配置在控制页。
                Section {
                    Toggle(isOn: summonBinding) {
                        HStack(spacing: Space.m) {
                            XiaohuiAvatar(connected: relay.connected)
                            Text("召唤小慧")
                                .foregroundStyle(relay.connected
                                    ? Color.green : Color.secondary)
                        }
                    }
                }

                // 实时日志与诊断页同款共享组件，放召唤小慧正下方（1.4）；
                // 1.7 进页面/选源自动拉、下拉刷新、最近 100 行
                LogSection(store: logStore)

                if !state.approvals.isEmpty {
                    Section("待批准") {
                        ForEach(state.approvals) { approval in
                            VStack(alignment: .leading, spacing: Space.s) {
                                Text(chineseCommandName(approval.title)).font(.headline)
                                Text(approval.detail)
                                    .font(.footnote).foregroundStyle(.secondary)
                                Button { decide(approval, true) } label: {
                                    CenteredActionLabel(title: "批准")
                                }
                                Button(role: .destructive) {
                                    decide(approval, false)
                                } label: {
                                    CenteredActionLabel(title: "拒绝",
                                                        destructive: true)
                                }
                            }
                            .padding(.vertical, Space.xs)
                        }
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
                    // 输出没内容收起不撑空白（1.6 清单 10）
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

                Section {
                    DisclosureGroup(isExpanded: $recordsExpanded) {
                        if state.operations.isEmpty {
                            Text(state.isOnline ? "暂无记录"
                                 : "离线，连上车机后显示")
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(state.operations) { record in
                                HStack {
                                    VStack(alignment: .leading,
                                           spacing: Space.xs) {
                                        Text(chineseCommandName(record.title))
                                        Text(record.detail)
                                            .font(.footnote)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Text(record.timeText)
                                        .font(.footnote)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    } label: {
                        Text("小慧操作记录")
                    }
                }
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

    private var summonBinding: Binding<Bool> {
        Binding(get: { relay.wantConnected }, set: { on in
            hapticTick()
            relay.appState = state
            if on { relay.connect() } else { relay.disconnect() }
        })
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

    private func decide(_ approval: ApprovalRequest, _ approved: Bool) {
        // 待批准来自小慧桥通道；
        // 此处只记本地决定，不向车机发请求。
        RelayClient.shared.sendApprovalDecision(
            replyTo: approval.id, approved: approved)
        OperationLog.append(title: approval.title,
                            detail: approved ? "已批准（本地记录）"
                                             : "已拒绝（本地记录）")
        state.approvals.removeAll { $0.id == approval.id }
        Task { await state.loadTerminalLists() }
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
                     : "填好后回首页点小慧贴纸，或在终端页拨开关召唤。")
            }
        }
        .navigationTitle("召唤小慧配置")
        .navigationBarTitleDisplayMode(.inline)
        .tabBarClearance()
        .keyboardDismissable()
        .onAppear { relay.appState = state }
    }
}
