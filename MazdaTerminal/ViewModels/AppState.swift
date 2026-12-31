import Foundation
import SwiftUI

@MainActor
final class AppState: ObservableObject {
    @Published var snapshot: VehicleSnapshot
    @Published var isOnline = false
    @Published var isRefreshing = false
    @Published var lastError: String?
    @Published var versions: [VersionItem] = []
    @Published var backups: [BackupItem] = []
    @Published var operations: [OperationRecord] = []
    @Published var approvals: [ApprovalRequest] = []

    let api = ConsoleAPI()

    init() {
        // 连不上时显示离线 + 上次状态（UserDefaults 缓存快照），不崩。
        snapshot = SnapshotCache.load() ?? .placeholder
    }

    var syncText: String {
        if isOnline { return "同步于刚刚" }
        if let date = snapshot.capturedAt {
            let f = DateFormatter()
            f.dateFormat = "M月d日 HH:mm"
            return "离线 · 上次状态 \(f.string(from: date))"
        }
        return "离线 · 尚未连上车机"
    }

    func refresh() async {
        lastError = nil
        isRefreshing = true
        defer { isRefreshing = false }
        do {
            var fresh = try await api.fetchStatus()
            fresh.watchdogState = await api.fetchWatchdogState()
            fresh.androidLinkAA = await api.fetchAndroidLinkAA()
            fresh.capturedAt = Date()
            snapshot = fresh
            isOnline = true
            lastError = nil
            SnapshotCache.save(fresh)
        } catch {
            isOnline = false
            lastError = (error as? LocalizedError)?.errorDescription
                ?? error.localizedDescription
        }
    }

    /// 开关类动作：先本地乐观更新，失败回滚并报错。
    func setSwitch(key: String, enabled: Bool,
                   apply: @escaping (inout VehicleSnapshot, Bool) -> Void) async {
        var optimistic = snapshot
        apply(&optimistic, enabled)
        snapshot = optimistic
        do {
            try await api.setSwitch(key: key, enabled: enabled)
            isOnline = true
            lastError = nil
        } catch {
            var reverted = snapshot
            apply(&reverted, !enabled)
            snapshot = reverted
            isOnline = false
            lastError = (error as? LocalizedError)?.errorDescription
                ?? error.localizedDescription
        }
    }

    func perform(_ action: () async throws -> Void) async {
        do {
            try await action()
            isOnline = true
            lastError = nil
        } catch {
            isOnline = false
            lastError = (error as? LocalizedError)?.errorDescription
                ?? error.localizedDescription
        }
    }

    /// 版本清单：采集车机侧组件 md5，
    /// 与已知良好版本比对的对照表待实机采集后补（未实测）。
    func loadUpgradeLists() async {
        await perform { [api] in
            let files: [(String, String)] = [
                ("shim", "/svp/etc/wireless/libcarplay_wifi_shim.so"),
                ("无线守护", "/svp/etc/wireless/carplay-wifi-daemon"),
                ("看门狗", "/svp/etc/wireless/wireless_watchdog.sh"),
                ("控制台", "/svp/etc/wireless/g5-web-console"),
            ]
            let cmd = "md5sum " + files.map(\.1).joined(separator: " ")
                + " 2>/dev/null"
            let out = try await api.exec(cmd)
            self.versions = files.map { name, path in
                let hash = out.split(separator: "\n")
                    .first { $0.hasSuffix(path) }
                    .map { String($0.split(separator: " ").first ?? "") }
                return VersionItem(id: path, name: name,
                                   version: hash.map { "md5 \($0.prefix(8))…" }
                                       ?? "未采集到",
                                   hash: hash)
            }
            // 备份列表：APP 侧备份目录，OTA 前由 APP 备份
            let ls = try await api.exec(
                "ls -1 /storage/data/g5_ota_backups/ 2>/dev/null")
            self.backups = ls.split(separator: "\n").map { name in
                BackupItem(id: String(name), title: String(name),
                           detail: "/storage/data/g5_ota_backups/",
                           hashVerified: false)
            }
        }
    }

    func loadTerminalLists() async {
        // 操作记录为 APP 本地记录；待批准来自小慧桥通道，
        // 通道设计未定前为空，不装数据。
        operations = OperationLog.load()
        approvals = []
    }
}
