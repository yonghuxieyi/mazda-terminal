import Foundation
import SwiftUI

@MainActor
final class AppState: ObservableObject {
    @Published var snapshot: VehicleSnapshot
    @Published var isOnline = false
    /// 最近一次成功拉到车机状态的时刻（1.9 第 6 条）。
    /// 首页「上次状态 X 前」与新鲜度判定都以它为准，
    /// 缓存快照绝不冒充实时：过期即未知/标上次。
    @Published private(set) var lastSuccessAt: Date?
    @Published var isRefreshing = false
    @Published var lastError: String?
    @Published var versions: [VersionItem] = []
    @Published var backups: [BackupItem] = []
    @Published var operations: [OperationRecord] = []
    @Published var approvals: [ApprovalRequest] = []

    let api = ConsoleAPI()

    /// 探活参数（1.9 第 6 条）：首页前台每 12 秒探一次，
    /// 状态接口短超时 2.5 秒、只试一次不重试，熄火锁车后
    /// 最迟约 15 秒首页就转未知，不再全绿冻结。
    static let probeInterval: TimeInterval = 12
    static let probeTimeout: TimeInterval = 2.5
    /// 新鲜度窗口：距上次成功超过 30 秒（约两个半探活周期）
    /// 即视为过期，缓存状态不再当实时显示。回前台探活完成前
    /// 也先按过期显示，不拿旧绿冒充。
    static let freshWindow: TimeInterval = 30

    private var probeInFlight = false
    private var activeMutations = 0

    init() {
        // 连不上时显示离线 + 上次状态（UserDefaults 缓存快照），不崩。
        snapshot = SnapshotCache.load() ?? .placeholder
        // 缓存快照的采集时刻就是上次成功时刻；冷启动 isOnline
        // 为假，首页按未知/上次显示，探活成功才转实时。
        lastSuccessAt = snapshot.capturedAt
    }

    /// 状态是否新鲜到可当实时显示：探活在线且未过新鲜度窗口。
    func isStatusFresh(now: Date = Date()) -> Bool {
        guard isOnline, let lastSuccessAt else { return false }
        return now.timeIntervalSince(lastSuccessAt) <= Self.freshWindow
    }

    /// 距上次成功的真实时长文案，随时间走字（1.9 第 6 条）：
    /// 30 秒内「刚刚」，之后分钟/小时前，超过一天给日期时刻。
    func lastStatusAgeText(now: Date = Date()) -> String {
        guard let lastSuccessAt else { return "未知" }
        let age = max(0, now.timeIntervalSince(lastSuccessAt))
        if age < Self.freshWindow { return "刚刚" }
        if age < 3600 {
            return "\(min(59, max(1, Int((age / 60).rounded()))))分钟前"
        }
        if age < 86400 {
            return "\(min(23, max(1, Int((age / 3600).rounded()))))小时前"
        }
        let f = DateFormatter()
        f.dateFormat = "M月d日 HH:mm"
        return f.string(from: lastSuccessAt)
    }

    var syncText: String {
        if lastSuccessAt == nil { return "离线 · 尚未连上车机" }
        return isStatusFresh()
            ? "同步于刚刚"
            : "离线 · 上次状态 \(lastStatusAgeText())"
    }

    /// 状态拉取成功统一入口：快照时刻与上次成功时刻同源，
    /// 召唤桥拉到真状态时也走这里（RelayClient.freshSnapshot）。
    func markStatusFetched(at date: Date) {
        lastSuccessAt = date
        isOnline = true
    }

    func refresh() async {
        await fetchStatus(silent: false)
    }

    /// 定时探活（1.9 第 6 条）：短超时、失败静默只翻离线态，
    /// 绝不弹「连不上车机」错误框（那是手动刷新才弹的）；
    /// 已有探活/手动刷新/开关动作在跑时跳过本轮，防并发
    /// 覆盖乐观更新。成功则整份快照换新（运行/内存随之走字）。
    func probeConsole() async {
        guard !probeInFlight, !isRefreshing, activeMutations == 0
        else { return }
        probeInFlight = true
        defer { probeInFlight = false }
        await fetchStatus(silent: true)
    }

    private func fetchStatus(silent: Bool) async {
        if !silent {
            lastError = nil
            isRefreshing = true
        }
        defer { if !silent { isRefreshing = false } }
        do {
            var fresh = silent
                ? try await api.fetchStatus(timeout: Self.probeTimeout,
                                            attempts: 1)
                : try await api.fetchStatus()
            // 状态接口一通就先发布新鲜快照（看门狗/Android 互联
            // 暂沿用旧值），不让两条 exec 查询拖住探活判定；
            // 查完再补，若期间已有更新快照则不覆盖。
            fresh.watchdogState = snapshot.watchdogState
            fresh.androidLinkAA = snapshot.androidLinkAA
            fresh.capturedAt = Date()
            snapshot = fresh
            markStatusFetched(at: fresh.capturedAt ?? Date())
            lastError = nil
            SnapshotCache.save(fresh)
            let watchdog = await api.fetchWatchdogState()
            let androidAA = await api.fetchAndroidLinkAA()
            if snapshot.capturedAt == fresh.capturedAt {
                snapshot.watchdogState = watchdog
                snapshot.androidLinkAA = androidAA
                SnapshotCache.save(snapshot)
            }
        } catch {
            // 连不上=未知，不是服务停止：只翻离线态，首页四卡
            // 转橙未知、5G 转灰、运行/内存标上次（语义见
            // HomeView.effective 注释）。快照保留作上次状态。
            isOnline = false
            if !silent {
                lastError = (error as? LocalizedError)?.errorDescription
                    ?? error.localizedDescription
            }
        }
    }

    /// 开关类动作：先本地乐观更新，失败回滚并报错。
    func setSwitch(key: String, enabled: Bool,
                   apply: @escaping (inout VehicleSnapshot, Bool) -> Void) async {
        activeMutations += 1
        defer { activeMutations -= 1 }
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
        activeMutations += 1
        defer { activeMutations -= 1 }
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
        // 待批准队列不清（1.9）：批准走系统弹窗，刷新列表不能把
        // 还没批的请求抹掉。
    }
}
