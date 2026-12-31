import Foundation
import UIKit

/// 「召唤小慧」中转客户端（APP 侧）。
/// 1.5：relayURL/pairingCode 改 @Published（原 UserDefaults 计算属性
/// 不触发视图刷新，填完召唤按钮不亮，老板 2026-12-31 实机抓）；
/// 切后台断开后回前台自动重连（wantConnected 记住召唤意图，
/// 手动断开/kill_switch 不自动重连）。未真机验。
/// 中转地址可配置（UserDefaults relay.url），默认空；部署后填 wss://…。
/// 只读命令本地白名单直接执行，改动/危险走批准卡，默认拒绝未知命令。
@MainActor
final class RelayClient: ObservableObject {
    static let shared = RelayClient()

    @Published var connected = false
    @Published var statusText = "未连接"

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
        send(type: "event", payload: ["kind": "kill_switch", "data": [:]])
        task?.cancel(with: .goingAway, reason: nil)
        task = nil
        connected = false
        statusText = "未连接"
        appState?.snapshot.xiaohuiConnected = false
        OperationLog.append(title: "断开小慧", detail: "本地断开")
    }

    /// 批准决定回中转（终端页批准卡调用）。
    func sendApprovalDecision(replyTo: String, approved: Bool) {
        send(type: "approval", payload: [
            "kind": "approval_decision",
            "reply_to": replyTo,
            "decision": approved ? "approved" : "rejected",
            "decided_by": "user",
            "decided_at": Int(Date().timeIntervalSince1970 * 1000),
        ])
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
            }
        case "approval":
            if payload["kind"] as? String == "approval_request",
               let replyTo = payload["reply_to"] as? String {
                let title = payload["command"] as? String ?? "待批准"
                let detail = (payload["reason"] as? String ?? "")
                    + " " + (payload["consequence"] as? String ?? "")
                appState?.approvals.append(
                    ApprovalRequest(id: replyTo, title: title, detail: detail))
            }
        case "request":
            await handleRequest(env: env, payload: payload)
        default:
            break
        }
    }

    /// 只读白名单（与 relay/server.py READONLY 对齐）；其余默认拒绝，
    /// 改动/危险须先经批准流由中转转发（未实测）。
    private func handleRequest(env: [String: Any],
                               payload: [String: Any]) async {
        let command = payload["command"] as? String ?? ""
        let replyTo = env["id"] as? String ?? ""
        guard let api = appState?.api else { return }
        do {
            let summary: String
            switch command {
            case "status.get", "carplay.status", "network.info",
                 "ping.console":
                await appState?.refresh()
                summary = appState?.isOnline == true ? "在线" : "离线"
            case "logs.tail":
                let log = try await api.fetchLogs(source: .mgr)
                summary = String(log.suffix(4000))
            case "version.get":
                summary = Bundle.main.infoDictionary?["CFBundleShortVersionString"]
                    as? String ?? "?"
            default:
                send(type: "response", payload: [
                    "reply_to": replyTo, "ok": false,
                    "error": "command not in local whitelist",
                    "summary": "本地白名单拒绝：\(command)",
                ])
                OperationLog.append(title: command, detail: "本地白名单拒绝")
                return
            }
            send(type: "response", payload: [
                "reply_to": replyTo, "ok": true,
                "result": ["summary": summary], "error": NSNull(),
                "summary": summary,
            ])
            OperationLog.append(title: command, detail: "只读已执行")
        } catch {
            send(type: "response", payload: [
                "reply_to": replyTo, "ok": false,
                "error": error.localizedDescription,
                "summary": "执行失败",
            ])
        }
    }
}
