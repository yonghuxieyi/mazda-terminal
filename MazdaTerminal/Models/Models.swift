import Foundation

/// 服务运行态。unknown = 尚未连上/无缓存，不冒充正常。
enum ServiceState: String, Codable {
    case running, stopped, unknown
    var label: String {
        switch self {
        case .running: return "运行"
        case .stopped: return "未开启"
        case .unknown: return "未知"
        }
    }
}

struct ServiceStatus: Identifiable, Codable, Equatable {
    var id: String          // 如 hotspot / carplayDaemon
    var name: String        // 显示名
    var state: ServiceState
}

/// 车辆/车机状态快照，由状态接口映射；
/// status 没有的字段（投屏中、麦克风上次结果）留 nil 显示未知，不冒充。
struct VehicleSnapshot: Codable, Equatable {
    var casting: Bool?              // 是否投屏中
    var dualMode: Bool?             // 双模运行
    var castProgress: Double?       // 0...1，示意进度条
    var hotspotSSID: String?
    var hotspotChannel: String?     // 如 5G · CH149
    var uptimeText: String?
    var freeMemoryMB: Int?
    var micSiriLastResult: String?  // 麦克风与 Siri 上次结果
    var carLifePeer: String?        // CarLife 手机状态
    var services: [ServiceStatus]
    var hudEnabled: Bool?
    var popupBlockEnabled: Bool?
    var carLifeEnabled: Bool?
    var adbEnabled: Bool?
    var sshEnabled: Bool?
    var telnetEnabled: Bool?
    var xiaohuiConnected: Bool?
    var watchdogState: ServiceState? // 看门狗：/api/status 无此项，exec 查进程（1.4）
    /// Android 互联选择（1.7）：true=androidauto、false=carlife、
    /// nil=没读到。状态接口无此项，刷新时读车机侧配置文件补
    /// （取值 androidauto/carlife）。
    var androidLinkAA: Bool? = nil
    var capturedAt: Date?

    /// 连接模式三项判定（1.7 老板定：无线双模/Android Auto/CarLife
    /// 单选打勾）。优先级：android_link=androidauto 时 CarLife 服务
    /// 已被停，打勾 Android Auto；否则无线模式打勾无线双模（无线
    /// CarLife 桥在双模内）；否则 carlife 打勾 CarLife。读不到回 nil
    /// 不打勾，不冒充。未实测（真机切换后打勾是否跟随待验）。
    var connectionMode: ConnectionMode? {
        if androidLinkAA == true { return .androidAuto }
        if dualMode == true { return .wirelessDual }
        if androidLinkAA == false { return .carLife }
        return nil
    }

    static let placeholder = VehicleSnapshot(
        casting: nil, dualMode: nil, castProgress: nil,
        hotspotSSID: nil, hotspotChannel: nil, uptimeText: nil,
        freeMemoryMB: nil, micSiriLastResult: nil, carLifePeer: nil,
        services: [
            .init(id: "hotspot", name: "热点 AP", state: .unknown),
            .init(id: "carplayDaemon", name: "CarPlay 守护", state: .unknown),
            .init(id: "carlifeBridge", name: "CarLife 桥接", state: .unknown),
            .init(id: "hud", name: "HUD 抬头显示", state: .unknown),
            .init(id: "popupBlock", name: "去开机 / 资讯弹窗", state: .unknown),
            .init(id: "adb", name: "无线调试", state: .unknown),
            .init(id: "ssh", name: "SSH 22", state: .unknown),
            .init(id: "telnet", name: "Telnet 23", state: .unknown),
        ],
        hudEnabled: nil, popupBlockEnabled: nil, carLifeEnabled: nil,
        adbEnabled: nil, sshEnabled: nil, telnetEnabled: nil,
        xiaohuiConnected: nil, watchdogState: nil, capturedAt: nil)
}

/// 连接模式三项（1.7）：控制页二级菜单单选。
enum ConnectionMode: String, CaseIterable, Identifiable {
    case wirelessDual, androidAuto, carLife
    var id: String { rawValue }
    var label: String {
        switch self {
        case .wirelessDual: return "无线双模"
        case .androidAuto: return "Android Auto"
        case .carLife: return "CarLife"
        }
    }
}

struct VersionItem: Identifiable, Codable, Equatable {
    var id: String
    var name: String
    var version: String
    var hash: String?
}

struct BackupItem: Identifiable, Codable, Equatable {
    var id: String
    var title: String
    var detail: String
    var hashVerified: Bool
}

struct OperationRecord: Identifiable, Codable, Equatable {
    var id: String
    var title: String
    var detail: String
    var timeText: String
    var state: String // APP 本地记录状态：已完成 / 已批准 / 已拒绝
}

/// 待批准请求（1.9）：系统弹窗展示中文标题+后果一句，
/// 英文命令名只小字附在消息末尾。paramsSummary 已脱敏
/// （密码/文件内容不进弹窗、不进操作记录）。
struct ApprovalRequest: Identifiable, Codable, Equatable {
    var id: String
    var title: String          // 英文命令名（小字附注用）
    var detail: String         // 后果一句话（弹窗消息主体）
    var reason: String = ""    // 小慧给的理由，可空
    var risk: String = "mutating" // mutating / dangerous
    var paramsSummary: String = ""
    var expiresAt: Date? = nil

    var isDangerous: Bool { risk == "dangerous" }
    /// 弹窗中文标题：动词短语，不露英文命令名
    /// （apple-hig-components.md components/alerts.md：
    /// 标题简短、按钮动词化，R22）。
    var chineseTitle: String {
        "小慧想" + chineseCommandName(title)
    }
}
