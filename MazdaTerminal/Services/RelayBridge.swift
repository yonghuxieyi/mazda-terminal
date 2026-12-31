import Foundation

/// 召唤直操桥命令分级表（1.9）：APP 本地再校验一遍，
/// 与中转侧白名单双重把关。只读直接执行；改动/危险必须
/// 先在本机系统弹窗批准，批准记录对上才真执行（见
/// RelayClient.handleRequest 的 approvedIDs 校验）。
/// 分级表全文与参数约定见本地分级文档（不入公开仓）。
enum RelayRisk: String {
    case readonly, mutating, dangerous
}

enum RelayCatalog {
    /// 只读：查状态/投屏/网络/日志/截图/哈希/进程/版本/自检。
    /// 固定模板的内部查询命令（看门狗进程、网卡地址）属只读，
    /// 参数不由发送方拼装。
    static let readonly: Set<String> = [
        "status.get", "carplay.status", "network.info", "ping.console",
        "logs.tail", "version.get", "files.hash", "process.list",
        "selftest.run",
        "console.status", "console.log", "console.screenshot",
        "screenshot.get",
    ]

    /// 改动：批准后执行，影响可逆或短暂断连。
    static let mutating: Set<String> = [
        "config.set_switch", "mode.switch", "service.restart",
        "console.action", "carplay.config", "video.play", "video.stop",
        "files.write", "package.install",
    ]

    /// 危险：批准弹窗红色按钮。任意命令执行、上传、删文件、
    /// 重启、关热点、改热点、开远程调试通道都在这一级。
    static let dangerous: Set<String> = [
        "terminal.exec", "console.exec", "console.upload",
        "console.action.dangerous", "files.write.dangerous",
        "files.delete", "hotspot.disable", "hotspot.config",
        "mode.wired", "network.reset", "system.reboot_safe",
        "console.reboot", "ota.apply", "config.factory_reset",
    ]

    static func risk(of command: String) -> RelayRisk? {
        if readonly.contains(command) { return .readonly }
        if mutating.contains(command) { return .mutating }
        if dangerous.contains(command) { return .dangerous }
        return nil // 默认拒绝未知命令
    }

    /// 18 动作里属危险级的：关热点切有线、改热点、重启、
    /// 开无线调试/SSH/Telnet 远程通道。其余为改动级。
    static let dangerousActions: Set<String> = [
        "mode_wired", "wifi_save", "reboot",
        "adb_on", "ssh_on", "telnet_on",
    ]

    static func actionRisk(_ action: String) -> RelayRisk? {
        guard ConsoleAPI.allActionNames.contains(action) else { return nil }
        return dangerousActions.contains(action) ? .dangerous : .mutating
    }

    /// 参数摘要（弹窗小字+操作记录用）：密码与文件内容永不展示，
    /// 只报长度；其余键值截断拼一行。
    static func paramsSummary(_ params: [String: Any]) -> String {
        let secretKeys: Set<String> = [
            "pass", "password", "pairing_code",
            "content", "content_base64",
        ]
        var parts: [String] = []
        for key in params.keys.sorted() {
            let value = params[key]
            if secretKeys.contains(key) {
                let n = (value as? String)?.count ?? 0
                parts.append("\(key)=〈已隐藏，\(n)字符〉")
            } else if let s = value as? String {
                parts.append("\(key)=\(String(s.prefix(120)))")
            } else if let n = value as? NSNumber {
                parts.append("\(key)=\(n)")
            } else if let arr = value as? [Any] {
                parts.append("\(key)=[\(arr.count)项]")
            } else if value is [String: Any] {
                parts.append("\(key)={…}")
            }
        }
        return String(parts.joined(separator: " ").prefix(300))
    }

    /// 大结果截断（1.9 定）：文本上限 12000 字符，保头 8000
    /// 保尾 3500、中间标明省略字数；日志取尾部；摘要上限
    /// 500 字符。截图转 JPEG 后 base64 上限见 RelayClient。
    static let maxTextChars = 12_000

    static func truncateText(_ text: String) -> (String, Bool) {
        guard text.count > maxTextChars else { return (text, false) }
        let omitted = text.count - 8_000 - 3_500
        return (String(text.prefix(8_000))
                + "\n…〈中间省略 \(omitted) 字符〉…\n"
                + String(text.suffix(3_500)), true)
    }

    static func truncateTail(_ text: String) -> (String, Bool) {
        guard text.count > maxTextChars else { return (text, false) }
        return ("…〈前面省略 \(text.count - maxTextChars) 字符〉…\n"
                + String(text.suffix(maxTextChars)), true)
    }
}
