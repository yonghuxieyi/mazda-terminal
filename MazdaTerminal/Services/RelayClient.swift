import Foundation
import UIKit

/// 「召唤小慧」中转客户端（APP 侧）。
/// 1.5：relayURL/pairingCode 改 @Published（原 UserDefaults 计算属性
/// 不触发视图刷新，填完召唤按钮不亮，老板 2026-12-31 实机抓）；
/// 切后台断开后回前台自动重连（wantConnected 记住召唤意图，
/// 手动断开/kill_switch 不自动重连）。未真机验。
/// 中转地址可配置（UserDefaults relay.url），默认空；部署后填 wss://…。
/// 1.9 直操桥：只读回真数据直接执行；改动/危险弹苹果标准
/// 系统弹窗，批准后凭本地批准记录真执行回结果；未知命令
/// 默认拒绝。分级表见 RelayBridge.swift 与本地分级文档。
@MainActor
final class RelayClient: ObservableObject {
    static let shared = RelayClient()

    @Published var connected = false
    @Published var statusText = "未连接"
    /// 操作中（2.0 第 4 条）：有命令正在执行时为真，
    /// 终端召唤行遛狗动画靠它跑起来。
    @Published private(set) var isOperating = false
    private var operatingCount = 0 {
        didSet { isOperating = operatingCount > 0 }
    }

    /// 免批准（2.0 第 2 条，老板定）：召唤配置里拨开后，
    /// 改动/危险命令不再弹批准窗、直接批准执行；默认关、
    /// 落盘，操作记录照样全留痕。出处 apple_hig
    /// references/apple-hig-components.md components/toggles.md
    /// （二元即时生效用系统开关、整行可点、状态不只靠颜色）。
    @Published var noApproval: Bool {
        didSet {
            UserDefaults.standard.set(noApproval,
                                      forKey: "relay.noApproval")
        }
    }

    /// 后台保活开关（2.0 第 1 条）：默认开，召唤连接期间
    /// 静音循环保活；拨关则切后台连接会被系统挂起。
    @Published var keepAliveEnabled: Bool {
        didSet {
            UserDefaults.standard.set(keepAliveEnabled,
                                      forKey: "relay.keepAlive")
            if keepAliveEnabled, wantConnected {
                KeepAlive.shared.start()
            } else if !keepAliveEnabled {
                KeepAlive.shared.stop()
            }
        }
    }

    /// APP 内聊天（2.0 第 3 条）：终端页跟小慧说话，
    /// 经中转 event/chat_message 双向转发（中转本就转发
    /// event，不用改中转）。agent 侧同协议收发。
    struct ChatMessage: Identifiable, Equatable {
        var id: String
        var fromXiaohui: Bool
        var text: String
        var timeText: String
    }
    @Published var chatMessages: [ChatMessage] = []

    func sendChat(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        send(type: "event", payload: [
            "kind": "chat_message",
            "data": ["text": String(trimmed.prefix(2000)),
                     "from": "app"],
        ])
        chatMessages.append(ChatMessage(
            id: UUID().uuidString, fromXiaohui: false,
            text: trimmed, timeText: Self.clockText()))
        if chatMessages.count > 100 {
            chatMessages.removeFirst(chatMessages.count - 100)
        }
    }

    private static func clockText() -> String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f.string(from: Date())
    }

    /// 本机批准记录（1.9）：请求 id → 过期时间。改动/危险命令
    /// 到达执行入口时必须对上这条记录才执行，中转单方面转发
    /// 或伪造请求过不了这一关。批准后 5 分钟内有效、用一次作废。
    private var approvedIDs: [String: Date] = [:]

    private var task: URLSessionWebSocketTask?
    private var sessionID: String?
    private var seq = 0
    weak var appState: AppState?

    @Published var relayURL: String {
        didSet { UserDefaults.standard.set(relayURL, forKey: "relay.url") }
    }
    @Published var pairingCode: String {
        didSet {
            UserDefaults.standard.set(pairingCode, forKey: "relay.pairing")
        }
    }

    /// 召唤开关状态持久保存（1.6 追加，老板定开关可以一直开着）：
    /// 落盘 UserDefaults，冷启动/回前台开关开着就自动连接，
    /// 只有手动拨关才断且不再自动连。@Published 供终端开关与
    /// 首页贴纸同步显示。
    @Published var wantConnected: Bool {
        didSet {
            UserDefaults.standard.set(wantConnected,
                                      forKey: "relay.wantConnected")
        }
    }

    init() {
        relayURL = UserDefaults.standard.string(forKey: "relay.url") ?? ""
        pairingCode = UserDefaults.standard.string(forKey: "relay.pairing")
            ?? ""
        wantConnected = UserDefaults.standard
            .bool(forKey: "relay.wantConnected")
        noApproval = UserDefaults.standard.bool(forKey: "relay.noApproval")
        keepAliveEnabled = UserDefaults.standard
            .object(forKey: "relay.keepAlive") as? Bool ?? true
        NotificationCenter.default.addObserver(
            forName: UIApplication.didBecomeActiveNotification,
            object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.reconnectIfNeeded() }
        }
        // 冷启动开关开着自动连（地址/配对码已填才连，缺配置不弹错）
        if wantConnected,
           !relayURL.trimmingCharacters(in: .whitespaces).isEmpty,
           !pairingCode.isEmpty {
            connect()
        }
    }

    private func reconnectIfNeeded() {
        guard wantConnected,
              !relayURL.trimmingCharacters(in: .whitespaces).isEmpty,
              !pairingCode.isEmpty else { return }
        if !connected {
            connect()
        } else {
            // 前台回来先 ping 验活，后台被系统掐断的连接 ping 会失败。
            task?.sendPing { [weak self] error in
                guard error != nil else { return }
                Task { @MainActor in
                    guard let self, self.wantConnected else { return }
                    self.connected = false
                    self.statusText = "连接断开"
                    self.connect()
                }
            }
        }
    }

    func toggle() {
        // 开关语义：开着（含连接中）点按=拨关，关着点按=拨开
        wantConnected ? disconnect() : connect()
    }

    func connect() {
        wantConnected = true
        let raw = relayURL.trimmingCharacters(in: .whitespaces)
        guard let url = URL(string: raw),
              url.scheme == "wss" || url.scheme == "ws" else {
            wantConnected = false
            statusText = "先填中转地址"
            appState?.lastError = "中转地址没填。在控制页「召唤小慧配置」里填服务器地址后再召唤。"
            return
        }
        statusText = "连接中…"
        if keepAliveEnabled { KeepAlive.shared.start() }
        startHeartbeat()
        let t = URLSession.shared.webSocketTask(with: url)
        task = t
        t.resume()
        send(type: "event", payload: [
            "kind": "hello",
            "data": ["role": "app", "protocol": 1,
                     "pairing_code": pairingCode],
        ])
        receiveLoop()
    }

    func disconnect() {
        wantConnected = false
        KeepAlive.shared.stop()
        heartbeatTimer?.invalidate()
        heartbeatTimer = nil
        send(type: "event", payload: ["kind": "kill_switch", "data": [:]])
        task?.cancel(with: .goingAway, reason: nil)
        task = nil
        connected = false
        statusText = "未连接"
        appState?.snapshot.xiaohuiConnected = false
        OperationLog.append(title: "断开小慧", detail: "本地断开")
    }

    /// 批准决定（1.9 系统弹窗调用）：先记本地批准记录，
    /// 再回中转；中转把原请求转回来时凭记录放行执行。
    /// 拒绝则不留记录，中转回小慧「用户拒绝」。
    func decideApproval(_ approval: ApprovalRequest, approved: Bool) {
        if approved {
            approvedIDs[approval.id] = Date().addingTimeInterval(300)
        }
        send(type: "approval", payload: [
            "kind": "approval_decision",
            "reply_to": approval.id,
            "decision": approved ? "approved" : "rejected",
            "decided_by": "user",
            "decided_at": Int(Date().timeIntervalSince1970 * 1000),
        ])
        OperationLog.append(
            title: approval.title,
            detail: (approved ? "已批准，待执行 " : "已拒绝 ")
                + approval.paramsSummary,
            state: approved ? "已批准" : "已拒绝")
        appState?.approvals.removeAll { $0.id == approval.id }
        appState?.operations = OperationLog.load()
    }

    /// 心跳+后台重连（2.0 第 1 条）：保活让进程在后台活着，
    /// 每 20 秒 ping 中转验活；连接被掐（来电话/网络切换）
    /// 时 receive 失败走 scheduleReconnect 自动重连，
    /// 不等老板切回前台。
    private var heartbeatTimer: Timer?
    private var reconnectScheduled = false

    private func startHeartbeat() {
        heartbeatTimer?.invalidate()
        heartbeatTimer = Timer.scheduledTimer(
            withTimeInterval: 20, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.wantConnected else { return }
                if self.connected {
                    self.send(type: "event",
                              payload: ["kind": "ping", "data": [:]])
                } else {
                    self.scheduleReconnect()
                }
            }
        }
    }

    private func scheduleReconnect() {
        guard wantConnected, !reconnectScheduled,
              !relayURL.trimmingCharacters(in: .whitespaces).isEmpty,
              !pairingCode.isEmpty else { return }
        reconnectScheduled = true
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard let self else { return }
            self.reconnectScheduled = false
            if self.wantConnected, !self.connected { self.connect() }
        }
    }

    private func send(type: String, payload: [String: Any]) {
        seq += 1
        var env: [String: Any] = [
            "id": UUID().uuidString,
            "type": type,
            "ts": Int(Date().timeIntervalSince1970 * 1000),
            "seq": seq,
            "payload": payload,
        ]
        if let sessionID { env["session_id"] = sessionID }
        guard let data = try? JSONSerialization.data(withJSONObject: env),
              let text = String(data: data, encoding: .utf8) else { return }
        task?.send(.string(text)) { _ in }
    }

    private func receiveLoop() {
        task?.receive { [weak self] result in
            Task { @MainActor in
                guard let self else { return }
                switch result {
                case .failure:
                    self.connected = false
                    self.statusText = "连接断开"
                    self.appState?.snapshot.xiaohuiConnected = false
                    // 后台被掐也自动重连（2.0 第 1 条）
                    self.scheduleReconnect()
                case .success(let message):
                    if case .string(let text) = message {
                        await self.handle(text)
                    }
                    self.receiveLoop()
                }
            }
        }
    }

    private func handle(_ text: String) async {
        guard let data = text.data(using: .utf8),
              let env = try? JSONSerialization.jsonObject(with: data)
                as? [String: Any],
              let type = env["type"] as? String,
              let payload = env["payload"] as? [String: Any] else { return }
        if let sid = env["session_id"] as? String { sessionID = sid }
        switch type {
        case "event":
            let kind = payload["kind"] as? String ?? ""
            if kind == "hello" || kind == "session_started" {
                connected = true
                statusText = "小慧已连接"
                appState?.snapshot.xiaohuiConnected = true
                OperationLog.append(title: "召唤小慧", detail: "中转已连接")
            } else if kind == "session_ended" || kind == "kill_switch" {
                disconnect()
            } else if kind == "chat_message" {
                let data = payload["data"] as? [String: Any] ?? [:]
                let text = (data["text"] as? String)
                    ?? (payload["text"] as? String) ?? ""
                if !text.isEmpty {
                    chatMessages.append(ChatMessage(
                        id: env["id"] as? String ?? UUID().uuidString,
                        fromXiaohui: true, text: text,
                        timeText: Self.clockText()))
                    if chatMessages.count > 100 {
                        chatMessages.removeFirst(chatMessages.count - 100)
                    }
                }
            }
        case "approval":
            if payload["kind"] as? String == "approval_request",
               let replyTo = payload["reply_to"] as? String {
                let command = payload["command"] as? String ?? ""
                let params = payload["params"] as? [String: Any] ?? [:]
                // 本地按分级表复核风险：console.action 里藏危险
                // 动作时弹窗按危险级红色按钮，不信任发送方自报
                var risk = RelayCatalog.risk(of: command) ?? .dangerous
                if command == "console.action" || command == "service.restart",
                   let action = params["action"] as? String,
                   RelayCatalog.actionRisk(action) == .dangerous {
                    risk = .dangerous
                }
                let expiresAt = (payload["expires_at"] as? NSNumber)
                    .map { Date(timeIntervalSince1970: $0.doubleValue / 1000) }
                let request = ApprovalRequest(
                    id: replyTo, title: command,
                    detail: payload["consequence"] as? String ?? "",
                    reason: payload["reason"] as? String ?? "",
                    risk: risk.rawValue,
                    paramsSummary: RelayCatalog.paramsSummary(params),
                    expiresAt: expiresAt)
                guard appState?.approvals.contains(where: { $0.id == replyTo })
                        != true else { break }
                // 免批准（2.0 第 2 条）：拨开直接批准执行不弹窗，
                // 记录留痕标明免批准，老板事后可查。
                if noApproval {
                    OperationLog.append(
                        title: command,
                        detail: "免批准直接执行 "
                            + request.paramsSummary,
                        state: "免批准")
                    decideApproval(request, approved: true)
                    break
                }
                appState?.approvals.append(request)
                OperationLog.append(title: command,
                                    detail: "待批准 " + request.paramsSummary,
                                    state: "待批准")
                appState?.operations = OperationLog.load()
                // 超时未批自动作废并关弹窗（与中转超时对齐）
                if let expiresAt {
                    let delay = max(1, expiresAt.timeIntervalSinceNow)
                    Task { @MainActor [weak self] in
                        try? await Task.sleep(
                            nanoseconds: UInt64(delay * 1_000_000_000))
                        guard let self,
                              self.appState?.approvals.contains(
                                where: { $0.id == replyTo }) == true
                        else { return }
                        self.appState?.approvals.removeAll { $0.id == replyTo }
                        OperationLog.append(title: command,
                                            detail: "批准超时作废",
                                            state: "已超时")
                        self.appState?.operations = OperationLog.load()
                    }
                }
            }
        case "request":
            await handleRequest(env: env, payload: payload)
        default:
            break
        }
    }

    // MARK: - 直操桥执行（1.9）

    /// 命令入口：本地分级复核 → 只读直接执行；改动/危险必须
    /// 对上本机批准记录（弹窗批准时记的）才执行，用一次作废。
    /// 未知命令默认拒绝。每条都留操作记录（参数脱敏）。
    private func handleRequest(env: [String: Any],
                               payload: [String: Any]) async {
        let command = payload["command"] as? String ?? ""
        let replyTo = env["id"] as? String ?? ""
        let params = payload["params"] as? [String: Any] ?? [:]
        guard let api = appState?.api else { return }
        guard let risk = RelayCatalog.risk(of: command) else {
            respond(replyTo: replyTo, ok: false,
                    error: "command not in local whitelist",
                    summary: "本地白名单拒绝：\(command)", data: nil)
            OperationLog.append(title: command, detail: "本地白名单拒绝",
                                state: "已拒绝")
            appState?.operations = OperationLog.load()
            return
        }
        if risk != .readonly {
            let expiry = approvedIDs.removeValue(forKey: replyTo)
            guard let expiry, expiry > Date() else {
                respond(replyTo: replyTo, ok: false,
                        error: "not approved on device",
                        summary: "未经本机批准，拒绝执行：\(command)",
                        data: nil)
                OperationLog.append(title: command,
                                    detail: "未经本机批准拒绝执行",
                                    state: "已拒绝")
                appState?.operations = OperationLog.load()
                return
            }
        }
        operatingCount += 1
        defer { operatingCount -= 1 }
        do {
            let outcome = try await execute(command: command,
                                            params: params, api: api)
            respond(replyTo: replyTo, ok: true, error: nil,
                    summary: outcome.summary, data: outcome.data)
            OperationLog.append(
                title: command,
                detail: RelayCatalog.paramsSummary(params)
                    + (outcome.summary.isEmpty ? "" : " → " + outcome.summary))
            appState?.operations = OperationLog.load()
        } catch {
            let message = (error as? LocalizedError)?.errorDescription
                ?? error.localizedDescription
            respond(replyTo: replyTo, ok: false, error: message,
                    summary: "执行失败：\(String(message.prefix(200)))",
                    data: ["online": appState?.isOnline ?? false])
            OperationLog.append(title: command,
                                detail: "失败 " + String(message.prefix(160)),
                                state: "失败")
            appState?.operations = OperationLog.load()
        }
    }

    private func respond(replyTo: String, ok: Bool, error: String?,
                         summary: String, data: [String: Any]?) {
        var result: [String: Any] = ["summary": String(summary.prefix(500))]
        if let data { result["data"] = data }
        send(type: "response", payload: [
            "reply_to": replyTo, "ok": ok,
            "result": result,
            "error": error ?? NSNull(),
            "summary": String(summary.prefix(500)),
        ])
    }

    private struct Outcome {
        var summary: String
        var data: [String: Any]?
    }

    // MARK: 参数读取

    private func str(_ params: [String: Any], _ key: String) -> String? {
        (params[key] as? String)?.trimmingCharacters(in: .whitespaces)
    }
    private func bool(_ params: [String: Any], _ key: String) -> Bool? {
        if let b = params[key] as? Bool { return b }
        if let n = params[key] as? NSNumber { return n.boolValue }
        if let s = params[key] as? String {
            if ["true", "1", "on"].contains(s.lowercased()) { return true }
            if ["false", "0", "off"].contains(s.lowercased()) { return false }
        }
        return nil
    }
    private func int(_ params: [String: Any], _ key: String) -> Int? {
        if let n = params[key] as? NSNumber { return n.intValue }
        if let s = params[key] as? String { return Int(s) }
        return nil
    }
    private func stringDict(_ params: [String: Any],
                            _ key: String) -> [String: String] {
        guard let dict = params[key] as? [String: Any] else { return [:] }
        var out: [String: String] = [:]
        for (k, v) in dict {
            if let s = v as? String { out[k] = s }
            else if let n = v as? NSNumber { out[k] = n.stringValue }
            else if let b = v as? Bool { out[k] = b ? "true" : "false" }
        }
        return out
    }

    // MARK: 状态真数据（第 3 条）

    /// 拉一次真状态并同步首页快照；失败抛错带离线原因，
    /// 不弹手机上的错误弹窗（那是给手动刷新用的）。
    private func freshSnapshot(api: ConsoleAPI) async throws
        -> VehicleSnapshot {
        do {
            var fresh = try await api.fetchStatus()
            fresh.watchdogState = await api.fetchWatchdogState()
            fresh.androidLinkAA = await api.fetchAndroidLinkAA()
            fresh.capturedAt = Date()
            if let connected = appState?.snapshot.xiaohuiConnected {
                fresh.xiaohuiConnected = connected
            }
            appState?.snapshot = fresh
            // 与首页探活同源记上次成功时刻（1.9 第 6 条）
            appState?.markStatusFetched(at: fresh.capturedAt ?? Date())
            SnapshotCache.save(fresh)
            return fresh
        } catch {
            appState?.isOnline = false
            throw error
        }
    }

    private func modeLabel(_ snap: VehicleSnapshot) -> String {
        switch snap.connectionMode {
        case .wirelessDual: return "无线双模"
        case .androidAuto: return "Android Auto"
        case .carLife: return "CarLife"
        case nil: return snap.dualMode == false ? "有线" : "未知"
        }
    }

    private func serviceState(_ snap: VehicleSnapshot,
                              _ id: String) -> String {
        snap.services.first { $0.id == id }?.state.label ?? "未知"
    }

    private func statusData(_ snap: VehicleSnapshot) -> [String: Any] {
        var services: [String: String] = [:]
        for s in snap.services { services[s.id] = s.state.label }
        let iso = ISO8601DateFormatter()
        return [
            "online": true,
            "connection_mode": modeLabel(snap),
            "mode_raw": snap.dualMode == true ? "wireless"
                : (snap.dualMode == false ? "wired" : "unknown"),
            "hotspot_ssid": snap.hotspotSSID ?? NSNull(),
            "hotspot_channel": snap.hotspotChannel ?? NSNull(),
            "uptime": snap.uptimeText ?? NSNull(),
            "free_memory_mb": snap.freeMemoryMB ?? NSNull(),
            "carplay_daemon": serviceState(snap, "carplayDaemon"),
            // 状态接口无投屏字段：守护运行不等于手机已投屏，不冒充
            "carplay_phone_connected": NSNull(),
            "carlife_bridge": serviceState(snap, "carlifeBridge"),
            "carlife_peer": snap.carLifePeer ?? NSNull(),
            "hud_enabled": snap.hudEnabled ?? NSNull(),
            "popup_block_enabled": snap.popupBlockEnabled ?? NSNull(),
            "watchdog": snap.watchdogState?.label ?? "未知",
            "android_link": snap.androidLinkAA == true ? "androidauto"
                : (snap.androidLinkAA == false ? "carlife" : "unknown"),
            "services": services,
            "captured_at": iso.string(from: snap.capturedAt ?? Date()),
            "app_version": appVersionText,
        ]
    }

    private var appVersionText: String {
        let info = Bundle.main.infoDictionary
        let v = info?["CFBundleShortVersionString"] as? String ?? "?"
        let b = info?["CFBundleVersion"] as? String ?? "?"
        return "\(v) (\(b))"
    }

    // MARK: 命令分发

    private func execute(command: String, params: [String: Any],
                         api: ConsoleAPI) async throws -> Outcome {
        switch command {
        // —— 只读真数据 ——
        case "status.get", "console.status":
            let snap = try await freshSnapshot(api: api)
            let summary = "在线，\(modeLabel(snap))，热点"
                + "\(snap.hotspotSSID ?? "未知")"
                + "（\(snap.hotspotChannel ?? "信道未知")），运行"
                + "\(snap.uptimeText ?? "未知")，CarPlay守护"
                + "\(serviceState(snap, "carplayDaemon"))，CarLife手机"
                + "\(snap.carLifePeer ?? "等待连接")，看门狗"
                + "\(snap.watchdogState?.label ?? "未知")"
            var data = statusData(snap)
            // 原始字段一并回（密码字段已在 ConsoleAPI 剔除）
            if let raw = try? await api.fetchStatusRaw() {
                data["raw"] = raw
            }
            return Outcome(summary: summary, data: data)

        case "carplay.status":
            let snap = try await freshSnapshot(api: api)
            var data = statusData(snap)
            data["note"] = "carplay_daemon是守护进程状态；"
                + "状态接口无投屏字段，手机是否已投屏未知"
            let summary = "连接模式\(modeLabel(snap))，CarPlay守护"
                + "\(serviceState(snap, "carplayDaemon"))，CarLife桥接"
                + "\(serviceState(snap, "carlifeBridge"))，CarLife手机"
                + "\(snap.carLifePeer ?? "等待连接")，HUD"
                + "\(snap.hudEnabled == true ? "开" : "关/未知")，运行"
                + "\(snap.uptimeText ?? "未知")"
            return Outcome(summary: summary, data: data)

        case "network.info":
            let snap = try await freshSnapshot(api: api)
            var data = statusData(snap)
            // 固定模板只读查询网卡地址，参数不由发送方拼装
            if let out = try? await api.exec(
                "ip -4 addr show wlan1 2>/dev/null; "
                + "ip route 2>/dev/null | head -5") {
                data["interfaces"] = String(out.prefix(2000))
            } else {
                data["interfaces"] = NSNull()
            }
            let summary = "热点\(snap.hotspotSSID ?? "未知")"
                + "（\(snap.hotspotChannel ?? "信道未知")），热点AP"
                + "\(serviceState(snap, "hotspot"))，模式"
                + "\(modeLabel(snap))，CarLife手机"
                + "\(snap.carLifePeer ?? "等待连接")，可用内存"
                + "\(snap.freeMemoryMB.map { "\($0)MB" } ?? "未知")"
            return Outcome(summary: summary, data: data)

        case "ping.console":
            let start = Date()
            let snap = try await freshSnapshot(api: api)
            let ms = Int(Date().timeIntervalSince(start) * 1000)
            return Outcome(
                summary: "控制台在线，往返约\(ms)毫秒，运行"
                    + "\(snap.uptimeText ?? "未知")",
                data: ["online": true, "latency_ms": ms,
                       "uptime": snap.uptimeText ?? NSNull()])

        case "logs.tail", "console.log":
            let sourceName = str(params, "source") ?? "mgr"
            guard let source = LogSource(rawValue: sourceName) else {
                throw ConsoleError.server(
                    "日志源不在白名单：\(sourceName)（可选 "
                    + LogSource.allCases.map(\.rawValue)
                        .joined(separator: "/") + "）")
            }
            let lines = min(max(int(params, "lines") ?? 100, 1), 200)
            let log = try await api.fetchLogs(source: source)
            let tail = log.split(separator: "\n", omittingEmptySubsequences: false)
                .suffix(lines).joined(separator: "\n")
            let (text, truncated) = RelayCatalog.truncateTail(tail)
            return Outcome(
                summary: "\(source.label)最近\(lines)行"
                    + (truncated ? "（已截断）" : ""),
                data: ["source": sourceName, "lines": lines,
                       "truncated": truncated, "log": text])

        case "version.get":
            return Outcome(
                summary: "APP版本 \(appVersionText)",
                data: ["app_version": appVersionText,
                       "ios_version": UIDevice.current.systemVersion])

        case "files.hash":
            var paths: [String] = []
            if let arr = params["paths"] as? [Any] {
                paths = arr.compactMap { $0 as? String }
            } else if let one = str(params, "path") {
                paths = [one]
            }
            guard !paths.isEmpty, paths.count <= 20 else {
                throw ConsoleError.server("paths 须为 1–20 个路径")
            }
            for path in paths { try Self.validateReadPath(path) }
            let out = try await api.exec(
                "md5sum " + paths.map { "'\($0)'" }.joined(separator: " ")
                + " 2>/dev/null")
            let (text, truncated) = RelayCatalog.truncateText(out)
            return Outcome(summary: "已查\(paths.count)个文件哈希",
                           data: ["md5sum": text, "truncated": truncated])

        case "process.list":
            let out = try await api.exec("ps 2>/dev/null | head -100")
            let (text, truncated) = RelayCatalog.truncateText(out)
            return Outcome(summary: "进程列表已拉取",
                           data: ["ps": text, "truncated": truncated])

        case "selftest.run":
            let snap = try await freshSnapshot(api: api)
            func check(_ name: String, _ state: ServiceState?) -> String {
                "\(name)：\(state?.label ?? "未知")"
            }
            let checks = [
                "控制台：在线",
                check("热点AP", snap.services.first { $0.id == "hotspot" }?.state),
                check("CarPlay守护",
                      snap.services.first { $0.id == "carplayDaemon" }?.state),
                check("CarLife桥接",
                      snap.services.first { $0.id == "carlifeBridge" }?.state),
                check("看门狗", snap.watchdogState),
                "可用内存：\(snap.freeMemoryMB.map { "\($0)MB" } ?? "未知")",
                "运行时间：\(snap.uptimeText ?? "未知")",
            ]
            return Outcome(summary: checks.joined(separator: "；"),
                           data: statusData(snap))

        case "console.screenshot", "screenshot.get":
            return try await screenshotOutcome(api: api)

        // —— 改动（已批准） ——
        case "config.set_switch":
            guard let key = str(params, "key"),
                  let enabled = bool(params, "enabled") else {
                throw ConsoleError.server("须带 key 与 enabled")
            }
            if key == "demo" {
                return Outcome(summary: "演示开关\(enabled ? "开" : "关")，"
                               + "无实际车机动作", data: nil)
            }
            try await api.setSwitch(key: key, enabled: enabled)
            let snap = try? await freshSnapshot(api: api)
            return Outcome(
                summary: "开关 \(key) 已\(enabled ? "打开" : "关闭")",
                data: snap.map { statusData($0) })

        case "mode.switch":
            guard let mode = str(params, "mode") else {
                throw ConsoleError.server("须带 mode")
            }
            let out: String
            switch mode {
            case "wireless", "wireless_dual":
                out = try await api.action(.modeWireless)
            case "android_aa", "androidauto":
                out = try await api.switchAndroidLink(toAA: true)
            case "android_carlife", "carlife":
                out = try await api.switchAndroidLink(toAA: false)
            case "wired":
                throw ConsoleError.server(
                    "切有线属危险级，请用 mode.wired 命令走危险批准")
            default:
                throw ConsoleError.server("未知模式：\(mode)")
            }
            return Outcome(summary: "已切换模式 \(mode)",
                           data: ["output": String(out.prefix(2000))])

        case "console.action", "service.restart":
            guard let action = str(params, "action") else {
                throw ConsoleError.server("须带 action（18 动作之一）")
            }
            guard let risk = RelayCatalog.actionRisk(action) else {
                throw ConsoleError.server("动作不在白名单：\(action)")
            }
            if command == "console.action", risk == .dangerous {
                throw ConsoleError.server(
                    "动作 \(action) 属危险级，请用 console.action.dangerous")
            }
            var actionParams = stringDict(params, "params")
            // wifi_save 等参数也可平铺在顶层
            for key in ["ssid", "pass", "ch", "icon", "dpi", "night"] {
                if actionParams[key] == nil, let v = str(params, key) {
                    actionParams[key] = v
                }
            }
            let out = try await api.actionRaw(action, params: actionParams)
            let (text, truncated) = RelayCatalog.truncateText(out)
            return Outcome(summary: "动作 \(action) 已执行",
                           data: ["output": text, "truncated": truncated])

        case "carplay.config":
            try await api.saveCarPlayUI(
                icon: str(params, "icon") ?? "Mazda",
                dpi: str(params, "dpi") ?? "std",
                night: str(params, "night") ?? "false")
            return Outcome(summary: "CarPlay界面配置已保存，重启后生效",
                           data: nil)

        case "video.play":
            guard let address = str(params, "address") else {
                throw ConsoleError.server("须带 address")
            }
            let out = try await api.playVideo(address: address)
            return Outcome(summary: "视频播放已启动",
                           data: ["output": String(out.prefix(2000))])

        case "video.stop":
            let out = try await api.stopVideo()
            return Outcome(summary: "视频播放已停止",
                           data: ["output": String(out.prefix(2000))])

        case "files.write", "package.install":
            return try await uploadOutcome(params: params, api: api,
                                           allowSystemPath: false)

        // —— 危险（已批准，红色按钮） ——
        case "terminal.exec", "console.exec":
            guard let cmd = str(params, "command"), !cmd.isEmpty else {
                throw ConsoleError.server("须带 command")
            }
            guard cmd.count <= 4000 else {
                throw ConsoleError.server("命令过长（上限 4000 字符）")
            }
            let out = try await api.exec(cmd)
            let (text, truncated) = RelayCatalog.truncateText(out)
            return Outcome(
                summary: "命令已执行，输出\(out.count)字符"
                    + (truncated ? "（已截断）" : ""),
                data: ["output": text, "truncated": truncated,
                       "output_chars": out.count])

        case "console.upload", "ota.apply", "files.write.dangerous":
            return try await uploadOutcome(params: params, api: api,
                                           allowSystemPath: true)

        case "console.action.dangerous":
            guard let action = str(params, "action") else {
                throw ConsoleError.server("须带 action（18 动作之一）")
            }
            guard RelayCatalog.actionRisk(action) != nil else {
                throw ConsoleError.server("动作不在白名单：\(action)")
            }
            var actionParams = stringDict(params, "params")
            for key in ["ssid", "pass", "ch", "icon", "dpi", "night"] {
                if actionParams[key] == nil, let v = str(params, key) {
                    actionParams[key] = v
                }
            }
            let out = try await api.actionRaw(action, params: actionParams)
            let (text, truncated) = RelayCatalog.truncateText(out)
            return Outcome(summary: "动作 \(action) 已执行",
                           data: ["output": text, "truncated": truncated])

        case "files.delete":
            guard let path = str(params, "path") else {
                throw ConsoleError.server("须带 path")
            }
            try Self.validateReadPath(path)
            guard !path.hasSuffix("/") else {
                throw ConsoleError.server("只删单个文件，不删目录")
            }
            let out = try await api.exec("rm -f '\(path)' && echo DELETED")
            return Outcome(summary: "已删除 \(path)",
                           data: ["output": String(out.prefix(1000))])

        case "hotspot.disable", "mode.wired":
            let out = try await api.action(.modeWired)
            appState?.isOnline = false
            return Outcome(
                summary: "已关热点切有线，控制台将断开，"
                    + "恢复靠U盘空文件或车机侧操作",
                data: ["output": String(out.prefix(1000))])

        case "hotspot.config":
            guard let ssid = str(params, "ssid"),
                  let pass = params["pass"] as? String,
                  let ch = str(params, "ch") else {
                throw ConsoleError.server("须带 ssid/pass/ch")
            }
            guard ["149", "157", "6"].contains(ch), pass.count >= 8 else {
                throw ConsoleError.server("信道仅 149/157/6，密码至少 8 位")
            }
            try await api.saveHotspot(ssid: ssid, password: pass, channel: ch)
            return Outcome(
                summary: "热点已改为 \(ssid)（信道\(ch)），无线栈重启中",
                data: nil)

        case "network.reset":
            let out = try await api.action(.modeWireless)
            return Outcome(summary: "无线双模已重启",
                           data: ["output": String(out.prefix(1000))])

        case "system.reboot_safe", "console.reboot":
            let out = try await api.action(.reboot)
            appState?.isOnline = false
            return Outcome(summary: "车机重启指令已发出",
                           data: ["output": String(out.prefix(1000))])

        case "config.factory_reset":
            throw ConsoleError.server(
                "恢复出厂无现成安全落点，本地拒绝执行，不冒充")

        default:
            throw ConsoleError.server("命令未实现：\(command)")
        }
    }

    /// 只读/删除路径白名单：系统与数据目录内、无引号分号空格、
    /// 无 ..，防借路径拼命令。
    private static func validateReadPath(_ path: String) throws {
        let prefixes = ["/svp/", "/storage/data/", "/tmp/"]
        let allowed = CharacterSet(charactersIn:
            "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"
            + "-._/+")
        guard prefixes.contains(where: { path.hasPrefix($0) }),
              !path.contains(".."),
              path.unicodeScalars.allSatisfy({ allowed.contains($0) })
        else {
            throw ConsoleError.server(
                "路径不允许：\(path)（仅 /svp/、/storage/data/、/tmp/ 下）")
        }
    }

    /// 上传（files.write/package.install/console.upload/ota.apply）：
    /// 内容走 content_base64 或 content 文本；目标路径过既有
    /// OTA 白名单；改动级不许写系统目录，危险级才可以。
    /// 单帧上限见本地分级文档：大文件分片传 /tmp 再拼。
    private func uploadOutcome(params: [String: Any], api: ConsoleAPI,
                               allowSystemPath: Bool) async throws -> Outcome {
        guard let path = str(params, "path") else {
            throw ConsoleError.server("须带 path")
        }
        if !allowSystemPath,
           path.hasPrefix("/svp/") {
            throw ConsoleError.server(
                "写系统目录属危险级，请用 files.write.dangerous 或 console.upload")
        }
        let data: Data
        if let b64 = params["content_base64"] as? String {
            guard let decoded = Data(base64Encoded: b64) else {
                throw ConsoleError.server("content_base64 解码失败")
            }
            data = decoded
        } else if let text = params["content"] as? String {
            data = Data(text.utf8)
        } else {
            throw ConsoleError.server("须带 content 或 content_base64")
        }
        guard data.count <= 1024 * 1024 else {
            throw ConsoleError.server(
                "单次上传上限 1MB，大文件分片传 /tmp 后用命令拼接")
        }
        try await api.uploadOTA(data: data, targetPath: path,
                                chmod: bool(params, "chmod") ?? false)
        return Outcome(summary: "已上传 \(data.count) 字节到 \(path)",
                       data: ["path": path, "bytes": data.count])
    }

    /// 截图：原图转 JPEG 压到中转单帧能装下再 base64 回传；
    /// 压不下只回元数据并明说，不塞爆通道。未真机验。
    private func screenshotOutcome(api: ConsoleAPI) async throws -> Outcome {
        let bmp = try await api.fetchScreenshot()
        guard let image = UIImage(data: bmp) else {
            throw ConsoleError.decode("截图不是可识别图片（\(bmp.count)字节）")
        }
        let maxBase64 = 180_000
        for width in [1280, 960, 800, 640] as [CGFloat] {
            let scaled = Self.scaled(image, maxWidth: width)
            for quality in [0.65, 0.5, 0.4] as [CGFloat] {
                guard let jpeg = scaled.jpegData(
                    compressionQuality: quality) else { continue }
                let b64 = jpeg.base64EncodedString()
                if b64.count <= maxBase64 {
                    return Outcome(
                        summary: "车机截图已回传（JPEG \(jpeg.count)字节）",
                        data: ["format": "jpeg", "base64": b64,
                               "bytes": jpeg.count,
                               "width": Int(scaled.size.width),
                               "height": Int(scaled.size.height),
                               "truncated": false])
                }
            }
        }
        return Outcome(
            summary: "截图压不进单帧上限，只回元数据；"
                + "请在APP控制页看截图",
            data: ["format": "bmp", "bytes": bmp.count,
                   "width": Int(image.size.width),
                   "height": Int(image.size.height),
                   "truncated": true])
    }

    private static func scaled(_ image: UIImage,
                               maxWidth: CGFloat) -> UIImage {
        guard image.size.width > maxWidth, image.size.width > 0
        else { return image }
        let ratio = maxWidth / image.size.width
        let size = CGSize(width: maxWidth,
                          height: image.size.height * ratio)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }
}
