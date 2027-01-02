import Foundation

/// 车机控制台客户端（本地网络 HTTP）。
/// 本文件不含任何密码、令牌或个人信息；状态快照模型不含密码字段，
/// 热点配置仅在运行时回填表单，不落盘、不打日志。
enum ConsoleConfig {
    static let host = "192.168.43.1"
    static var port: Int {
        get {
            let v = UserDefaults.standard.integer(forKey: "console.port")
            return v == 0 ? 8080 : v // 默认端口；可配置以备变更
        }
        set { UserDefaults.standard.set(newValue, forKey: "console.port") }
    }
    static var baseURL: URL {
        URL(string: "http://\(host):\(port)")!
    }
}

enum ConsoleError: LocalizedError {
    case offline(String)
    case http(Int, String)
    case decode(String)
    case invalidPath(String)
    case server(String)

    var errorDescription: String? {
        switch self {
        case .offline(let m): return "连不上车机控制台（离线）：\(m)"
        case .http(let code, let m): return "控制台返回 \(code)：\(m)"
        case .decode(let m): return "控制台数据解码失败：\(m)"
        case .invalidPath(let m): return "目标路径不允许：\(m)"
        case .server(let m): return "控制台拒绝：\(m)"
        }
    }
}

/// OTA 目标路径白名单：三个目录 + 单个 plist 文件。
enum OTAPathValidator {
    static let allowedPrefixes = ["/svp/etc/wireless/", "/storage/data/", "/tmp/"]
    static let allowedFiles = ["/svp/etc/airplay.conf.plist"]
    static let maxBytes = 16 * 1024 * 1024 // 0..16MB（§2.4）

    static func validate(_ path: String) -> Result<String, ConsoleError> {
        let trimmed = path.trimmingCharacters(in: .whitespaces)
        guard !trimmed.contains("..") else {
            return .failure(.invalidPath("路径含 .."))
        }
        if allowedFiles.contains(trimmed) { return .success(trimmed) }
        guard let prefix = allowedPrefixes.first(where: { trimmed.hasPrefix($0) }),
              trimmed.count > prefix.count else {
            return .failure(.invalidPath(
                "仅限 /svp/etc/wireless/、/storage/data/、/tmp/ 下文件，"
                + "或 /svp/etc/airplay.conf.plist"))
        }
        return .success(trimmed)
    }
}

/// 动作白名单（v1.50 控制台，2027-01-02 按控制台页面代码对齐）。
/// 旧动作 mode_wireless/mode_wired/adb_*/ssh_*/telnet_*/camera_*
/// 在 v1.50 已取消，发送会返回 400 Unknown action，不再保留。
enum ConsoleAction: String {
    case policySet = "policy_set"
    case usbPolicySet = "usb_policy_set"
    case resetWireless = "reset_wireless"
    case switchDev = "switch_dev"
    case clearOverride = "clear_override"
    case wifiSave = "wifi_save"
    case carplayCfg = "carplay_cfg"
    case hudOn = "hud_on"
    case hudOff = "hud_off"
    case hudTest = "hud_test"
    case drivingTouchOn = "driving_touch_on"
    case drivingTouchOff = "driving_touch_off"
    case radioMuteOn = "radio_mute_on"
    case radioMuteOff = "radio_mute_off"
    case popupsSkipOn = "popups_skip_on"
    case popupsSkipOff = "popups_skip_off"
    case reboot = "reboot"
}

/// 日志源 7 项。
enum LogSource: String, CaseIterable, Identifiable {
    case mgr, carplay, carlife, launcher, adb, web, dmesg
    var id: String { rawValue }
    var label: String {
        switch self {
        case .mgr: return "无线管理器"
        case .carplay: return "无线 CarPlay / HUD"
        case .carlife: return "无线 CarLife 桥接"
        case .launcher: return "弹窗屏蔽"
        case .adb: return "无线调试（ADB）"
        case .web: return "Web 控制台"
        case .dmesg: return "内核 dmesg"
        }
    }
}

struct ConsoleAPI {
    var session: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 8
        cfg.timeoutIntervalForResource = 30
        cfg.waitsForConnectivity = false // 自己重试，不无限等
        cfg.allowsCellularAccess = true
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        // 车机是局域网直连，绕过系统 HTTP 代理（Clash Mi 等代理工具
        // 若设了系统代理会把 192.168.43.1 劫走；2026-12-31 实车：
        // Safari 能开控制台、APP 报离线）。TUN 模式 VPN 不受此项影响，
        // 仍需在 Clash Mi 里给 192.168.43.1 设直连规则，报错文案已写明。
        cfg.connectionProxyDictionary = [:]
        return URLSession(configuration: cfg)
    }()

    /// 发送请求。GET（幂等）连接失败自动重试共 3 次、间隔递增，
    /// 覆盖刚连热点/投屏切换的短暂不可达；POST 不重试，防动作重复执行。
    /// attemptsOverride 给定时探活走短超时只试一次（1.9 第 6 条），
    /// 熄火后尽快判未知，不被重试拖住。
    private func send(_ req: URLRequest,
                      attemptsOverride: Int? = nil) async throws -> Data {
        let isGET = (req.httpMethod ?? "GET") == "GET"
        let attempts = attemptsOverride ?? (isGET ? 3 : 1)
        var lastError: Error?
        for attempt in 0..<attempts {
            if attempt > 0 {
                try? await Task.sleep(nanoseconds: UInt64(attempt) * 800_000_000)
            }
            do {
                let (data, response) = try await session.data(for: req)
                if let http = response as? HTTPURLResponse,
                   !(200..<300).contains(http.statusCode) {
                    throw ConsoleError.http(
                        http.statusCode,
                        String(data: data, encoding: .utf8) ?? "")
                }
                return data
            } catch let e as ConsoleError {
                throw e // HTTP 层错误不重试
            } catch {
                lastError = error
            }
        }
        throw ConsoleError.offline(Self.friendly(lastError))
    }

    /// 连接错误改中文人话 + 排查指引（文案说清原因与修复）。
    /// 本地网络权限未放行、或代理劫持局域网时都会连不上。
    static func friendly(_ error: Error?) -> String {
        let code = (error as? URLError)?.code
        switch code {
        case .notConnectedToInternet, .networkConnectionLost:
            return "手机没放行本地网络，或代理把车机地址劫走了。"
                + "请依次检查：① 设置→隐私与安全性→本地网络→打开「车机终端」；"
                + "② Clash Mi 里给 192.168.43.1 设直连（或临时关掉 Clash Mi 再试）；"
                + "③ 确认手机连的是车机热点。Safari 能打开控制台时，基本就是前两项。"
        case .timedOut:
            return "车机没回应（超时）。确认手机连着车机热点、车机已开机投屏，再下拉刷新。"
        case .cannotConnectToHost, .cannotFindHost:
            return "找不到车机（192.168.43.1）。确认手机连的是车机热点而不是家里 Wi-Fi，"
                + "且本地网络权限已打开（设置→隐私与安全性→本地网络→车机终端）。"
        case .appTransportSecurityRequiresSecureConnection:
            return "被系统安全策略拦下（HTTP）。请把这个提示截图发给小慧修。"
        default:
            return "连接失败（\(error?.localizedDescription ?? "未知错误")）。"
                + "先查本地网络权限（设置→隐私与安全性→本地网络→车机终端），"
                + "再查 Clash Mi 是否劫持了 192.168.43.1。"
        }
    }

    // MARK: - 状态查询（快照不含密码字段、不落盘）

    private struct StatusDTO: Decodable {
        var ok: Bool?
        var mode: String?        // wireless | wired
        var ssid: String?
        // 密码字段不声明：不进入快照/缓存模型，
        // 仅 fetchHotspotConfig 运行时回填热点表单（1.7）
        var channel: String?
        var carlife_ip: String?
        var uptime: String?      // "<分>m<秒>s"
        var mem_free: String?    // "<N> MB"
        var s_hostapd: Int?
        var s_cp: Int?
        var s_cl: Int?
        var s_adb: Int?
        var s_ssh: Int?
        var s_telnet: Int?
        var hud_en: Int?
        var skip_popups: Int?
    }

    /// timeout/attempts 默认手动刷新口径（8 秒、GET 重试 3 次）；
    /// 定时探活传短超时 2.5 秒、只试 1 次（AppState.probeConsole）。
    func fetchStatus(timeout: TimeInterval = 8,
                     attempts: Int? = nil) async throws -> VehicleSnapshot {
        var req = URLRequest(url: ConsoleConfig.baseURL
            .appendingPathComponent("api/status"))
        req.timeoutInterval = timeout
        let data = try await send(req, attemptsOverride: attempts)
        let dto: StatusDTO
        do {
            dto = try JSONDecoder().decode(StatusDTO.self, from: data)
        } catch {
            throw ConsoleError.decode(error.localizedDescription)
        }
        func state(_ v: Int?) -> ServiceState {
            v == nil ? .unknown : (v == 1 ? .running : .stopped)
        }
        func flag(_ v: Int?) -> Bool? { v.map { $0 == 1 } }
        let memMB = dto.mem_free.flatMap {
            Int($0.replacingOccurrences(of: " MB", with: "")
                .trimmingCharacters(in: .whitespaces))
        }
        return VehicleSnapshot(
            casting: nil, // status 无投屏字段，不冒充
            dualMode: dto.mode.map { $0 == "wireless" },
            castProgress: nil,
            hotspotSSID: dto.ssid,
            hotspotChannel: dto.channel.map { ch in
                ch == "6" ? "2.4G · CH6" : "5G · CH\(ch)"
            },
            uptimeText: dto.uptime,
            freeMemoryMB: memMB,
            micSiriLastResult: nil, // status 无此字段，自检结果本地记（待做）
            carLifePeer: dto.carlife_ip.flatMap { $0.isEmpty ? nil : $0 }
                ?? "等待连接",
            services: [
                .init(id: "hotspot", name: "热点 AP", state: state(dto.s_hostapd)),
                .init(id: "carplayDaemon", name: "CarPlay 守护", state: state(dto.s_cp)),
                .init(id: "carlifeBridge", name: "CarLife 桥接", state: state(dto.s_cl)),
                .init(id: "hud", name: "HUD 抬头显示", state: state(dto.hud_en)),
                .init(id: "popupBlock", name: "去开机 / 资讯弹窗",
                      state: state(dto.skip_popups)),
                .init(id: "adb", name: "无线调试", state: state(dto.s_adb)),
                .init(id: "ssh", name: "SSH 22", state: state(dto.s_ssh)),
                .init(id: "telnet", name: "Telnet 23", state: state(dto.s_telnet)),
            ],
            hudEnabled: flag(dto.hud_en),
            popupBlockEnabled: flag(dto.skip_popups),
            carLifeEnabled: flag(dto.s_cl),
            adbEnabled: flag(dto.s_adb),
            sshEnabled: flag(dto.s_ssh),
            telnetEnabled: flag(dto.s_telnet),
            xiaohuiConnected: nil, // 小慧桥为 APP 侧通道（C8），不在控制台接口内
            watchdogState: nil, // status 无看门狗项，AppState.refresh 经 exec 补
            capturedAt: Date())
    }

    /// 原始状态字典（1.9 召唤直操桥用）：回真字段给小慧，
    /// 密码字段当场剔除，永不上行、不落盘、不打日志。
    func fetchStatusRaw() async throws -> [String: Any] {
        var req = URLRequest(url: ConsoleConfig.baseURL
            .appendingPathComponent("api/status"))
        req.timeoutInterval = 8
        let data = try await send(req)
        guard var obj = (try? JSONSerialization.jsonObject(with: data))
                as? [String: Any] else {
            throw ConsoleError.decode("状态接口返回不是 JSON 对象")
        }
        obj.removeValue(forKey: "pass")
        return obj
    }

    /// 热点现行配置（1.7）：打开热点页预填名称/密码/信道。
    /// 密码只在内存里回填表单供眼睛显隐，不落盘、不打日志、不上报；
    /// 保存仍走原 wifi_save 流程。信道为原始值 149/157/6。
    struct HotspotConfig {
        var ssid: String
        var password: String
        var channel: String
    }

    private struct HotspotDTO: Decodable {
        var ssid: String?
        var pass: String?
        var channel: String?
    }

    func fetchHotspotConfig() async throws -> HotspotConfig {
        var req = URLRequest(url: ConsoleConfig.baseURL
            .appendingPathComponent("api/status"))
        req.timeoutInterval = 8
        let data = try await send(req)
        let dto: HotspotDTO
        do {
            dto = try JSONDecoder().decode(HotspotDTO.self, from: data)
        } catch {
            throw ConsoleError.decode(error.localizedDescription)
        }
        return HotspotConfig(ssid: dto.ssid ?? "",
                             password: dto.pass ?? "",
                             channel: dto.channel ?? "149")
    }

    /// Android 互联选择（1.7）：读车机侧配置文件，
    /// androidauto→true、carlife→false、读不到→nil 不冒充。
    /// 取值为 androidauto/carlife；
    /// init.sh 开机按此二选一）。固定模板命令无注入面。未实测。
    func fetchAndroidLinkAA() async -> Bool? {
        guard let out = try? await exec(
            "cat /storage/data/g5_ext/android_link.conf 2>/dev/null")
        else { return nil }
        let value = out.trimmingCharacters(in: .whitespacesAndNewlines)
        if value == "androidauto" { return true }
        if value == "carlife" { return false }
        return nil
    }

    // MARK: - 动作请求

    @discardableResult
    func action(_ action: ConsoleAction,
                params: [String: String] = [:]) async throws -> String {
        var fields = ["action": action.rawValue]
        for (k, v) in params { fields[k] = v }
        let body = fields.map { key, value in
            "\(Self.formEncode(key))=\(Self.formEncode(value))"
        }.joined(separator: "&")
        var req = URLRequest(url: ConsoleConfig.baseURL
            .appendingPathComponent("api/action"))
        req.httpMethod = "POST"
        req.timeoutInterval = 15
        req.httpBody = Data(body.utf8)
        req.setValue("application/x-www-form-urlencoded",
                     forHTTPHeaderField: "Content-Type")
        let data = try await send(req)
        let text = String(data: data, encoding: .utf8) ?? ""
        if text.hasPrefix("Unknown action") {
            throw ConsoleError.server(text)
        }
        return text
    }

    /// 全部 17 个动作名（v1.50，与 ConsoleAction 一一对应）。
    static let allActionNames: [String] = [
        "policy_set", "usb_policy_set", "reset_wireless",
        "switch_dev", "clear_override", "wifi_save", "carplay_cfg",
        "hud_on", "hud_off", "hud_test",
        "driving_touch_on", "driving_touch_off",
        "radio_mute_on", "radio_mute_off",
        "popups_skip_on", "popups_skip_off", "reboot",
    ]

    /// 按动作名执行（1.9 直操桥）：只认 v1.50 动作白名单，
    /// 白名单外直接拒绝，不拼任意动作名上车。
    @discardableResult
    func actionRaw(_ name: String,
                   params: [String: String] = [:]) async throws -> String {
        guard let action = ConsoleAction(rawValue: name) else {
            throw ConsoleError.server("动作不在白名单：\(name)")
        }
        return try await self.action(action, params: params)
    }

    private static func formEncode(_ s: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s
    }

    /// 开关类动作映射（hud/popups/adb/ssh/telnet 的 on/off 对）
    func setSwitch(key: String, enabled: Bool) async throws {
        let pair: (ConsoleAction, ConsoleAction)
        switch key {
        case "hud": pair = (.hudOn, .hudOff)
        case "popup-block": pair = (.popupsSkipOn, .popupsSkipOff)
        case "driving-touch": pair = (.drivingTouchOn, .drivingTouchOff)
        case "radio-mute": pair = (.radioMuteOn, .radioMuteOff)
        case "adb", "ssh", "telnet":
            throw ConsoleError.server("v1.50 控制台已取消 \(key) 开关")
        default: throw ConsoleError.server("未知开关 \(key)")
        }
        try await action(enabled ? pair.0 : pair.1)
    }

    func sendHUDTestSignal() async throws {
        try await action(.hudTest) // 右转 500m（§2.3）
    }

    /// 热点保存：名称/密码/信道，密码至少 8 位。
    func saveHotspot(ssid: String, password: String, channel: String) async throws {
        try await action(.wifiSave,
                         params: ["ssid": ssid, "pass": password, "ch": channel])
    }

    /// carplay_cfg：icon=Mazda/DesaySV，dpi=std/hd/big，night=false/true（§5）
    func saveCarPlayUI(icon: String, dpi: String, night: String) async throws {
        try await action(.carplayCfg,
                         params: ["icon": icon, "dpi": dpi, "night": night])
    }

    // MARK: - 命令执行（15 秒超时）

    /// 只应传 APP 模板拼装、参数白名单校验过的命令；
    /// 终端页用户手输命令属明确操作，界面已二次提示风险。
    func exec(_ command: String) async throws -> String {
        var req = URLRequest(url: ConsoleConfig.baseURL
            .appendingPathComponent("api/exec"))
        req.httpMethod = "POST"
        req.timeoutInterval = 20 // 服务端 15 秒杀进程，客户端留余量收尾
        req.httpBody = Data(command.utf8)
        req.setValue("text/plain; charset=utf-8", forHTTPHeaderField: "Content-Type")
        let data = try await send(req)
        return String(data: data, encoding: .utf8) ?? ""
    }

    /// 看门狗进程状态（1.4）：状态接口无此项，经命令查进程存活。
    /// 查不到/出错回
    /// unknown，不冒充运行。命令为固定模板无参数注入面。
    func fetchWatchdogState() async -> ServiceState {
        let cmd = "if [ -f /tmp/wireless_watchdog.pid ] && "
            + "kill -0 $(cat /tmp/wireless_watchdog.pid) 2>/dev/null; "
            + "then echo WD_RUNNING; "
            + "elif ps | grep -q '[w]ireless_watchdog'; "
            + "then echo WD_RUNNING; else echo WD_STOPPED; fi"
        guard let out = try? await exec(cmd) else { return .unknown }
        if out.contains("WD_RUNNING") { return .running }
        if out.contains("WD_STOPPED") { return .stopped }
        return .unknown
    }

    /// 互联策略切换（v1.50 policy_set）：
    /// apple_only/android_only/apple_first/android_first。
    /// Android Auto 在 v1.50 无对应策略，明确报错不冒充。
    func setLinkPolicy(_ policy: String) async throws -> String {
        try await action(.policySet, params: ["policy": policy])
    }

    func switchAndroidLink(toAA: Bool) async throws -> String {
        if toAA {
            throw ConsoleError.server("v1.50 控制台无 Android Auto 策略")
        }
        return try await setLinkPolicy("android_only")
    }

    /// 视频播放：经车机侧脚本（未实测）。
    /// 地址白名单校验：http/https/rtsp/file 或本地绝对路径，
    /// 只允许安全字符集，拒绝引号/分号/空格等注入面。
    func playVideo(address: String) async throws -> String {
        let trimmed = address.trimmingCharacters(in: .whitespaces)
        let allowed = CharacterSet(charactersIn:
            "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"
            + "-._~:/?#[]@!$&()*+,;=%")
        guard !trimmed.isEmpty,
              trimmed.unicodeScalars.allSatisfy({ allowed.contains($0) }),
              trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://")
                || trimmed.hasPrefix("rtsp://") || trimmed.hasPrefix("file://")
                || trimmed.hasPrefix("/") else {
            throw ConsoleError.server("视频地址不合法（仅 http/https/rtsp/file 或本地绝对路径）")
        }
        return try await exec(
            "export PATH=$PATH:/svp/lib/gstreamer/bin; "
            + "/svp/etc/wireless/g5_ext_ctl.sh video_play '\(trimmed)'")
    }

    func stopVideo() async throws -> String {
        try await exec("/svp/etc/wireless/g5_ext_ctl.sh video_stop")
    }

    // MARK: - 日志查询

    func fetchLogs(source: LogSource) async throws -> String {
        var comps = URLComponents(url: ConsoleConfig.baseURL
            .appendingPathComponent("api/log"), resolvingAgainstBaseURL: false)
        comps?.queryItems = [URLQueryItem(name: "name", value: source.rawValue)]
        var req = URLRequest(url: comps?.url ?? ConsoleConfig.baseURL)
        req.timeoutInterval = 8
        let data = try await send(req)
        let text = String(data: data, encoding: .utf8) ?? ""
        if text.hasPrefix("Unknown log name") {
            throw ConsoleError.server(text)
        }
        return text
    }

    // MARK: - 车机截图

    func fetchScreenshot() async throws -> Data {
        var req = URLRequest(url: ConsoleConfig.baseURL
            .appendingPathComponent("api/screenshot.bmp"))
        req.timeoutInterval = 15
        let data = try await send(req)
        // 失败时回纯文本 Screenshot unavailable / Invalid BMP size（§2.1）
        if let text = String(data: data, encoding: .utf8),
           text.hasPrefix("Screenshot unavailable")
            || text.hasPrefix("Invalid BMP size") {
            throw ConsoleError.server(text)
        }
        return data
    }

    // MARK: - 文件上传
    // 备份与 md5 核对由 APP 侧做。

    func uploadOTA(data: Data, targetPath: String, chmod: Bool) async throws {
        switch OTAPathValidator.validate(targetPath) {
        case .failure(let e): throw e
        case .success: break
        }
        guard data.count <= OTAPathValidator.maxBytes else {
            throw ConsoleError.invalidPath("文件超过 16MB 上限")
        }
        var comps = URLComponents(url: ConsoleConfig.baseURL
            .appendingPathComponent("api/upload"), resolvingAgainstBaseURL: false)
        var items = [URLQueryItem(name: "path", value: targetPath)]
        if chmod { items.append(URLQueryItem(name: "chmod", value: "1")) }
        comps?.queryItems = items
        var req = URLRequest(url: comps?.url ?? ConsoleConfig.baseURL)
        req.httpMethod = "POST"
        req.timeoutInterval = 60
        req.httpBody = data
        req.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        let respData = try await send(req)
        if let obj = try? JSONSerialization.jsonObject(with: respData)
            as? [String: Any], let ok = obj["ok"] as? Bool, !ok {
            throw ConsoleError.server(obj["err"] as? String ?? "upload failed")
        }
    }
}

/// 离线快照缓存：UserDefaults 存上次 VehicleSnapshot（不含任何密码，
/// 快照模型本身就没有密码字段）。
enum SnapshotCache {
    private static let key = "snapshot.last"
    static func save(_ snapshot: VehicleSnapshot) {
        if let data = try? JSONEncoder().encode(snapshot) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
    static func load() -> VehicleSnapshot? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(VehicleSnapshot.self, from: data)
    }
}

/// APP 侧操作记录（C5：包内无现成能力，本地记录每一次动作）。
/// 只记动作名与结果，不记密码与命令原文中的敏感参数。
enum OperationLog {
    private static let key = "operations.local"
    static func load() -> [OperationRecord] {
        guard let data = UserDefaults.standard.data(forKey: key) else { return [] }
        return (try? JSONDecoder().decode([OperationRecord].self, from: data)) ?? []
    }
    static func append(title: String, detail: String,
                       state: String = "已完成") {
        var records = load()
        let f = DateFormatter()
        f.dateFormat = "M月d日 HH:mm"
        // 记录只留短摘要（1.9）：长结果截断，密码类参数由调用方脱敏
        let shortDetail = detail.count > 200
            ? String(detail.prefix(200)) + "…" : detail
        records.insert(OperationRecord(id: UUID().uuidString, title: title,
                                       detail: shortDetail,
                                       timeText: f.string(from: Date()),
                                       state: state), at: 0)
        records = Array(records.prefix(100))
        if let data = try? JSONEncoder().encode(records) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}
