import SwiftUI
import UIKit

/// 诊断页：全面自检只查不改。状态机 待查/查中/正常/有问题/未测；
/// 需要配合的项轮到暂停弹提示，可跳过记未测；
/// 结果三组（有问题在前：问题+证据+建议 / 正常 / 未测）。
/// 1.7：「把报告发给小慧」改「把日志发给小慧」，点按复制当前
/// 日志源最近 100 行，老板粘贴到聊天发小慧。
struct DiagnosticsView: View {
    @EnvironmentObject private var state: AppState
    @StateObject private var logStore = LogStore()
    @State private var logCopied = false
    @State private var logCopyFailed = false

    enum CheckState: Equatable {
        case pending, running, ok, problem, untested
        var label: String {
            switch self {
            case .pending: return "待查"
            case .running: return "查中"
            case .ok: return "正常"
            case .problem: return "有问题"
            case .untested: return "未测"
            }
        }
    }

    struct CheckItem: Identifiable {
        var id: String
        var name: String
        var needsCooperation: String? // 非 nil = 轮到暂停提示的配合说明
        var state: CheckState = .pending
        var evidence: String = ""
        var advice: String = ""
    }

    @State private var items: [CheckItem] = DiagnosticsView.defaultItems()
    @State private var isRunning = false
    @State private var cooperationPrompt: CheckItem?
    @State private var cooperationContinuation: CheckedContinuation<Bool, Never>?

    static func defaultItems() -> [CheckItem] {
        [
            .init(id: "connection", name: "连接与投屏", needsCooperation: nil),
            .init(id: "hotspot", name: "热点与信道", needsCooperation: nil),
            .init(id: "daemons", name: "守护与桥接服务", needsCooperation: nil),
            .init(id: "mic-siri", name: "麦克风与 Siri",
                  needsCooperation: "请长按方向盘语音键，对 Siri 说一句话，看车机有没有反应。"),
            .init(id: "call-audio", name: "通话声音",
                  needsCooperation: "请拨打或接听一通电话，确认车机扬声器与麦克风声音正常。"),
            .init(id: "hud", name: "HUD 显示",
                  needsCooperation: "将发送右转 500m 测试信号，请看抬头显示有没有出现转向提示。"),
            .init(id: "wired-switch", name: "有线 / 无线切换",
                  needsCooperation: "请用数据线插上手机，确认是否自动切换到有线 CarPlay。"),
            .init(id: "versions", name: "版本与文件哈希", needsCooperation: nil),
            .init(id: "log-scan", name: "日志错误扫描", needsCooperation: nil),
            .init(id: "popup-block", name: "去弹窗", needsCooperation: nil),
            .init(id: "debug-channels", name: "调试通道状态", needsCooperation: nil),
        ]
    }

    private var finishedCount: Int {
        items.filter { $0.state == .ok || $0.state == .problem
            || $0.state == .untested }.count
    }
    private var problems: [CheckItem] { items.filter { $0.state == .problem } }
    private var oks: [CheckItem] { items.filter { $0.state == .ok } }
    private var untested: [CheckItem] { items.filter { $0.state == .untested } }

    var body: some View {
        NavigationStack {
            // 内容栏：系统 Form = insetGrouped 圆角分组列表（苹果标准，
            // R02 优先系统组件 / R17 间距阶梯，未真机验观感）。
            Form {
                Section {
                    if isRunning || finishedCount > 0 {
                        ProgressView(value: Double(finishedCount),
                                     total: Double(items.count)) {
                            Text("进度 \(finishedCount)/\(items.count)")
                                .font(.footnote)
                        }
                    }
                    Button {
                        Task { await runAll() }
                    } label: {
                        HStack(spacing: Space.s) {
                            if isRunning { ProgressView() }
                            CenteredActionLabel(
                                title: isRunning ? "自检进行中…"
                                    : "开始全面自检")
                        }
                    }
                    .disabled(isRunning)
                } header: {
                    Text("全面自检")
                }

                if finishedCount > 0 {
                    resultSections
                }

                Section("检测项") {
                    ForEach(items) { item in
                        HStack {
                            Text(item.name)
                            if item.needsCooperation != nil {
                                Text("需配合").font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            stateBadge(item.state)
                        }
                    }
                }

                Section {
                    Button { copyLogForXiaohui() } label: {
                        Label(logCopied ? "已复制，粘贴发给小慧"
                              : (logCopyFailed ? "没拉到日志，再点一次"
                                 : "把日志发给小慧"),
                              systemImage: logCopied
                                  ? "checkmark" : "doc.on.doc")
                            .foregroundStyle(Color.accentColor)
                            .frame(maxWidth: .infinity)
                            .contentShape(Rectangle())
                    }
                }

                LogSection(store: logStore)
            }
            .navigationTitle("诊断")
            .tabBarClearance()
            .refreshable {
                // 下拉刷新拉最新：状态与当前日志源一起刷（1.7）
                await state.refresh()
                await logStore.load(api: state.api)
            }
            .alert("需要你配合", isPresented: cooperationPresented) {
                Button("已配合，继续") { resolveCooperation(true) }
                Button("跳过，记未测", role: .cancel) { resolveCooperation(false) }
            } message: {
                Text(cooperationPrompt.map { "\($0.name)：\($0.needsCooperation ?? "")" } ?? "")
            }
        }
    }

    /// 点按复制当前选中日志源最近 100 行（带源名+时间抬头），
    /// 没拉到先拉最新；复制后短暂显示已复制，失败显示重试文案。
    private func copyLogForXiaohui() {
        Task {
            if let text = await logStore.copyText(api: state.api) {
                UIPasteboard.general.string = text
                logCopyFailed = false
                logCopied = true
                try? await Task.sleep(nanoseconds: 2_500_000_000)
                logCopied = false
            } else {
                logCopied = false
                logCopyFailed = true
                try? await Task.sleep(nanoseconds: 2_500_000_000)
                logCopyFailed = false
            }
        }
    }

    private var cooperationPresented: Binding<Bool> {
        Binding(get: { cooperationPrompt != nil },
                set: { if !$0 { resolveCooperation(false) } })
    }

    @ViewBuilder
    private var resultSections: some View {
        if !problems.isEmpty {
            Section("有问题 · \(problems.count) 项") {
                ForEach(problems) { item in
                    VStack(alignment: .leading, spacing: Space.xs) {
                        Text(item.name).foregroundStyle(.red)
                        if !item.evidence.isEmpty {
                            Text("证据：\(item.evidence)")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                        if !item.advice.isEmpty {
                            Text("建议：\(item.advice)")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, Space.xs)
                }
            }
        }
        if !oks.isEmpty {
            Section("正常 · \(oks.count) 项") {
                ForEach(oks) { item in
                    HStack {
                        Text(item.name)
                        Spacer()
                        Text("正常").foregroundStyle(.green)
                    }
                }
            }
        }
        if !untested.isEmpty {
            Section("未测 · \(untested.count) 项") {
                ForEach(untested) { item in
                    HStack {
                        Text(item.name)
                        Spacer()
                        Text("未测").foregroundStyle(.orange)
                    }
                }
            }
        }
    }

    private func stateBadge(_ s: CheckState) -> some View {
        Group {
            switch s {
            case .running: ProgressView()
            default:
                Text(s.label)
                    .foregroundStyle(s == .ok ? Color.green
                        : (s == .problem ? Color.red
                           : (s == .untested ? Color.orange : Color.secondary)))
            }
        }
        .font(.footnote)
    }

    // MARK: - 自检流程

    private func runAll() async {
        isRunning = true
        items = Self.defaultItems()
        for index in items.indices {
            items[index].state = .running
            if items[index].id == "hud" {
                // 先发右转 500m 测试信号，再弹提示让用户看 HUD
                await state.perform { try await state.api.sendHUDTestSignal() }
            }
            if let prompt = items[index].needsCooperation, !prompt.isEmpty {
                let cooperated = await waitCooperation(item: items[index])
                if !cooperated {
                    items[index].state = .untested
                    items[index].evidence = "用户跳过配合"
                    continue
                }
            }
            await check(itemAt: index)
        }
        isRunning = false
    }

    /// 单项检查（只查不改）：组合状态查询 + 模板命令 + 日志扫描。
    /// 需配合项以用户确认作证据。
    private func check(itemAt index: Int) async {
        let id = items[index].id
        func set(_ st: CheckState, _ evidence: String, _ advice: String = "") {
            items[index].state = st
            items[index].evidence = evidence
            items[index].advice = advice
        }
        do {
            switch id {
            case "mic-siri", "call-audio", "hud", "wired-switch":
                set(.ok, "用户已配合确认")
            case "versions":
                let out = try await state.api.exec(
                    "md5sum /svp/etc/wireless/libcarplay_wifi_shim.so "
                    + "/svp/etc/wireless/carplay-wifi-daemon "
                    + "/svp/etc/wireless/wireless_watchdog.sh "
                    + "/svp/etc/wireless/g5-web-console 2>/dev/null")
                let lines = out.split(separator: "\n").count
                if lines >= 4 {
                    set(.ok, "4 个文件 md5 已采集（对照表待实机补）")
                } else {
                    set(.problem, "只采集到 \(lines)/4 个文件 md5",
                        "检查无线包文件是否齐全")
                }
            case "log-scan":
                let log = try await state.api.fetchLogs(source: .mgr)
                let hits = log.split(separator: "\n").filter {
                    $0.lowercased().contains("error")
                        || $0.lowercased().contains("fail")
                }
                if hits.isEmpty {
                    set(.ok, "无线管理器日志无 error/fail 行")
                } else {
                    set(.problem, "日志含 \(hits.count) 行 error/fail",
                        "点「把日志发给小慧」复制日志原文发给小慧")
                }
            default:
                // connection/hotspot/daemons/popup-block/debug-channels
                // 均以 /api/status 为据（服务灯短暂熄灭可能是看门狗自愈，B11）
                await state.refresh()
                guard state.isOnline else {
                    set(.untested, "连不上控制台，未能检查",
                        "确认已连车机热点")
                    return
                }
                let snap = state.snapshot
                func svc(_ sid: String) -> ServiceState {
                    snap.services.first { $0.id == sid }?.state ?? .unknown
                }
                switch id {
                case "connection":
                    set(.ok, "控制台可达，模式 "
                        + (snap.dualMode == true ? "无线双模" : "有线/未知"))
                case "hotspot":
                    if svc("hotspot") == .running {
                        set(.ok, "热点 \(snap.hotspotSSID ?? "") \(snap.hotspotChannel ?? "")")
                    } else {
                        set(.problem, "热点 AP 未运行", "看无线管理器日志")
                    }
                case "daemons":
                    let cp = svc("carplayDaemon") == .running
                    let cl = svc("carlifeBridge") == .running
                    if cp && cl {
                        set(.ok, "CarPlay 守护与 CarLife 桥接均运行")
                    } else {
                        set(.problem,
                            "CarPlay 守护 \(cp ? "运行" : "未运行")、CarLife 桥接 \(cl ? "运行" : "未运行")",
                            "稍等看门狗自愈后复检；仍异常把日志发给小慧")
                    }
                case "popup-block":
                    set(svc("popupBlock") == .running ? .ok : .problem,
                        svc("popupBlock") == .running
                            ? "去弹窗已启用（重启生效）" : "去弹窗未启用",
                        svc("popupBlock") == .running ? "" : "控制页打开后重启车机")
                case "debug-channels":
                    set(.ok, "无线调试 \(svc("adb").label)、SSH \(svc("ssh").label)、"
                        + "Telnet \(svc("telnet").label)")
                default:
                    set(.untested, "无检查方法")
                }
            }
        } catch {
            set(.untested, "检查失败："
                + ((error as? LocalizedError)?.errorDescription
                   ?? error.localizedDescription))
        }
    }

    private func waitCooperation(item: CheckItem) async -> Bool {
        await withCheckedContinuation { continuation in
            cooperationContinuation = continuation
            cooperationPrompt = item
        }
    }

    private func resolveCooperation(_ cooperated: Bool) {
        cooperationPrompt = nil
        cooperationContinuation?.resume(returning: cooperated)
        cooperationContinuation = nil
    }


}
