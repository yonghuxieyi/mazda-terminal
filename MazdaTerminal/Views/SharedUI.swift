import SwiftUI
import UIKit

/// 一级卡片行：图标 + 标题 + 当前状态，点进二级页。
/// 箭头只用系统 NavigationLink 自带 chevron，不自画（1.3 修双箭头；
/// apple-hig-components.md lists-and-tables 行结构附件 chevron，R02）。
/// 触控 ≥44pt（R07），圆角/间距走 DesignTokens（R17），未真机验。
struct CardRow: View {
    var symbol: String
    var title: String
    var status: String
    var tint: Color = .accentColor

    var body: some View {
        HStack(spacing: Space.m) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 36, height: 36)
                .background(tint)
                .clipShape(RoundedRectangle(cornerRadius: 9))
            Text(title).foregroundStyle(.primary)
                .lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength: Space.s)
            Text(status)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .layoutPriority(1)
        }
        .contentShape(Rectangle())
    }
}

/// 键盘收回（苹果标准）：键盘上方「完成」+ 下滑收键盘。
/// 用在所有含输入框的页（R02 系统组件，未真机验）。
struct KeyboardDismiss: ViewModifier {
    @FocusState private var focused: Bool
    func body(content: Content) -> some View {
        content
            .scrollDismissesKeyboard(.interactively)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("完成") {
                        UIApplication.shared.sendAction(
                            #selector(UIResponder.resignFirstResponder),
                            to: nil, from: nil, for: nil)
                    }
                }
            }

    }
}

extension View {
    func keyboardDismissable() -> some View { modifier(KeyboardDismiss()) }
    /// 底部药丸留白（1.6 清单 3）：滚动内容底部加 96pt 边距，
    /// 滑到底最后一张卡完整露在悬浮药丸上面，不钻药丸底下。
    /// 出处 layout.md 安全区与边距 R06，未真机验。
    func tabBarClearance() -> some View {
        contentMargins(.bottom, 96, for: .scrollContent)
    }
}

/// 震动触感（1.6 清单 6）：开关拨动给一记轻震，
/// UIImpactFeedbackGenerator 系统触感，未真机验。
func hapticTick() {
    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
}

/// 卡通小慧头像图标（1.6 清单 6）：贴纸图裁圆头像，
/// 连上彩色+绿圈，未连轻微降饱和不要太灰（1.8 老板定）。终端召唤行/控制配置入口共用。
struct XiaohuiAvatar: View {
    var connected: Bool
    var size: CGFloat = 36
    var body: some View {
        Image("XiaohuiSticker")
            .resizable()
            .scaledToFill()
            .frame(width: size, height: size)
            .clipShape(Circle())
            .saturation(connected ? 1.05 : 0.72)
            .opacity(connected ? 1 : 0.88)
            .overlay(Circle().stroke(
                connected ? Color.green : Color.secondary.opacity(0.4),
                lineWidth: 2))
            .accessibilityHidden(true)
    }
}

/// 操作记录/批准卡命令名换中文（1.6 清单 9）。
func chineseCommandName(_ raw: String) -> String {
    switch raw {
    case "status.get": return "查状态"
    case "carplay.status": return "查投屏"
    case "network.info": return "查网络"
    case "logs.tail": return "拉日志"
    case "selftest.run": return "跑自检"
    case "version.get": return "查版本"
    case "files.hash": return "查文件哈希"
    case "process.list": return "查进程"
    case "ping.console": return "探控制台"
    case "config.set_switch": return "改开关"
    case "package.install": return "装包"
    case "mode.switch": return "切模式"
    case "service.restart": return "重启服务"
    case "files.write": return "写文件"
    case "hotspot.disable": return "关热点"
    case "network.reset": return "重置网络"
    case "system.reboot_safe": return "安全重启"
    case "ota.apply": return "热更新"
    case "terminal.exec": return "执行命令"
    case "files.delete": return "删文件"
    case "config.factory_reset": return "恢复出厂"
    case "console.status": return "查状态"
    case "console.log": return "拉日志"
    case "console.screenshot", "screenshot.get": return "截车机屏"
    case "console.action", "console.action.dangerous": return "执行车机动作"
    case "console.exec": return "执行命令"
    case "console.upload": return "上传文件到车机"
    case "console.reboot": return "重启车机"
    case "carplay.config": return "改投屏界面"
    case "video.play": return "在车机播放视频"
    case "video.stop": return "停止车机视频"
    case "files.write.dangerous": return "写车机系统文件"
    case "hotspot.config": return "改车机热点"
    case "mode.wired": return "关热点切有线"
    default: return raw
    }
}

/// 车机截图 sheet（系统导航栏 + 完成 + detents，R21/R22）。
struct ScreenshotSheet: View {
    var image: UIImage?
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            Group {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .padding(Space.l)
                }
            }
            .navigationTitle("车机截图")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

/// 主要动作按钮标签（1.4 老板定标准尺寸）：高度由 PrimaryGlassButtonStyle
/// 定死主按钮 50pt，不再 minHeight 44 叠 .controlSize(.large) 双重撑高
/// （巨型药丸根因）。出处 apple_hig references/apple-hig-components.md
/// components/buttons.md「典型按钮高约 44–50pt、命中区 ≥44pt、iOS 26
/// 默认胶囊形、.glass 按钮样式」，合规 R07，未真机验。
struct PrimaryActionLabel: View {
    var title: String
    var subtitle: String? = nil
    var body: some View {
        VStack(spacing: 2) {
            Text(title)
            if let subtitle {
                Text(subtitle).font(.footnote).opacity(0.85)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

/// 设置列表动作行：居中蓝字/红字整行可点（lists-and-tables，R02）。
struct CenteredActionLabel: View {
    var title: String
    var destructive = false
    var body: some View {
        Text(title)
            .foregroundStyle(destructive ? Color.red : Color.accentColor)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
    }
}

/// 液态玻璃材质（1.4 老板定：首页浮动元素与各页按钮统一液态玻璃，
/// 与底部药丸同一语言，底部药丸本身不动）。
/// 出处：apple_hig references/apple-hig-foundations.md
/// foundations/liquid-glass.md「只用于导航/控件层、每区域一层、
/// Regular 变体、.glassEffect()/.buttonStyle(.glass)，26 之前回退
/// 标准材质集」+ foundations/materials.md「.ultraThinMaterial 回退、
/// 降低透明度给实底」。
/// 兼容取舍：部署目标 iOS 17 且 CI 有 macos-15（iOS 18 SDK）兜底腿，
/// .glassEffect/.buttonStyle(.glass) 在旧 SDK 无此符号会编译失败，
/// 故用 ultraThinMaterial + 高光描边 + 柔影自绘玻璃观感，两腿同码；
/// iOS 26 真机折射效果未验（R28）。
struct LiquidGlassBackground<S: Shape>: View {
    var shape: S
    var tint: Color? = nil
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        ZStack {
            if reduceTransparency {
                shape.fill(Color(.secondarySystemBackground))
            } else {
                shape.fill(.ultraThinMaterial)
            }
            if let tint {
                shape.fill(tint.opacity(reduceTransparency ? 0.9 : 0.55))
            }
            shape.stroke(
                LinearGradient(colors: [.white.opacity(0.65),
                                        .white.opacity(0.12)],
                               startPoint: .topLeading,
                               endPoint: .bottomTrailing),
                lineWidth: 1)
        }
        .shadow(color: Color.black.opacity(0.18), radius: 10, y: 4)
        .accessibilityHidden(true)
    }
}

extension View {
    /// 给任意浮动元素套液态玻璃底（圆角矩形）。
    func liquidGlass(cornerRadius: CGFloat = Radius.card,
                     tint: Color? = nil) -> some View {
        background(LiquidGlassBackground(
            shape: RoundedRectangle(cornerRadius: cornerRadius,
                                    style: .continuous),
            tint: tint))
    }
}

/// 主按钮：50pt 高液态玻璃胶囊（buttons.md 典型高 44–50pt 取上限作
/// 主按钮，R07）。整行宽为默认；fullWidth=false 时按内容宽+16pt 边距。
struct PrimaryGlassButtonStyle: ButtonStyle {
    var tint: Color = .accentColor
    var fullWidth = true
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, fullWidth ? Space.l : Space.l)
            .frame(maxWidth: fullWidth ? .infinity : nil,
                   minHeight: Space.primaryButton)
            .background(LiquidGlassBackground(shape: Capsule(), tint: tint))
            .opacity(isEnabled ? (configuration.isPressed ? 0.75 : 1) : 0.45)
            .contentShape(Capsule())
    }
}

/// 次按钮：44pt 高液态玻璃胶囊（buttons.md 命中区 ≥44pt，R07）。
struct SecondaryGlassButtonStyle: ButtonStyle {
    var destructive = false
    var fullWidth = true
    var height: CGFloat = Space.touch // 与主按钮成对时传 primaryButton 对齐
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body)
            .foregroundStyle(destructive ? Color.red : Color.primary)
            .padding(.horizontal, Space.l)
            .frame(maxWidth: fullWidth ? .infinity : nil,
                   minHeight: height)
            .background(LiquidGlassBackground(shape: Capsule()))
            .opacity(isEnabled ? (configuration.isPressed ? 0.75 : 1) : 0.45)
            .contentShape(Capsule())
    }
}

/// 日志状态（1.7）：诊断页「把日志发给小慧」按钮与日志区共用
/// 同一份，按钮真能拿到当前选中源与最新内容，不是样子货；
/// 终端页自带一份。显示与复制都只取最近 100 行（老板定）。
@MainActor
final class LogStore: ObservableObject {
    @Published var source: LogSource = .mgr
    @Published var text = ""
    @Published var message: String?
    @Published var isLoading = false
    @Published var hasLoaded = false
    private var requestSeq = 0

    /// 截最近 100 行：去掉尾部空行后取末 100 行。
    static func tail100(_ raw: String) -> String {
        var lines = raw.components(separatedBy: "\n")
        while lines.last?.isEmpty == true { lines.removeLast() }
        return lines.suffix(100).joined(separator: "\n")
    }

    func load(api: ConsoleAPI) async {
        requestSeq += 1
        let seq = requestSeq
        let src = source
        isLoading = true
        defer { if seq == requestSeq { isLoading = false } }
        do {
            let raw = try await api.fetchLogs(source: src)
            guard seq == requestSeq else { return } // 已切源，丢弃旧结果
            text = Self.tail100(raw)
            message = nil
            hasLoaded = true
        } catch {
            guard seq == requestSeq else { return }
            message = (error as? LocalizedError)?.errorDescription
                ?? error.localizedDescription
            hasLoaded = true
        }
    }

    /// 「把日志发给小慧」复制文本：没拉到先拉最新再复制；
    /// 带日志源名+时间抬头。拉不到回 nil（message 已置错误）。
    func copyText(api: ConsoleAPI) async -> String? {
        if text.isEmpty { await load(api: api) }
        guard !text.isEmpty else { return nil }
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return "车机日志 · \(source.label) · \(f.string(from: Date()))"
            + "（最近 100 行）\n" + text
    }
}

/// 共享实时日志区（1.7 老板定）：删刷新按钮、删复制按钮/小图标；
/// 进页面自动拉、选日志源自动刷新、页面下拉刷新拉最新；
/// 显示最近 100 行，原文长按选中复制（textSelection）。
/// lists-and-tables insetGrouped 行结构+页眉页脚
/// （apple-hig-components.md，R02），未真机验。
struct LogSection: View {
    @EnvironmentObject private var state: AppState
    @ObservedObject var store: LogStore

    var body: some View {
        Section {
            Picker("日志源", selection: $store.source) {
                ForEach(LogSource.allCases) { source in
                    Text(source.label).tag(source)
                }
            }
            .onChange(of: store.source) { _, _ in
                Task { await store.load(api: state.api) }
            }
            .onAppear {
                // 进页面自动拉（切回本页同样拉最新）
                Task { await store.load(api: state.api) }
            }
            if store.isLoading && store.text.isEmpty {
                HStack(spacing: Space.s) {
                    ProgressView()
                    Text("加载中…").foregroundStyle(.secondary)
                }
            } else if !store.text.isEmpty {
                ScrollView {
                    Text(store.text)
                        .font(.system(.caption, design: .monospaced))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                }
                .frame(maxHeight: 180)
            } else if store.hasLoaded && store.message == nil {
                Text("暂无日志").foregroundStyle(.secondary)
            }
        } header: {
            Text("实时日志")
        } footer: {
            if let message = store.message {
                Text(message)
            }
        }
    }
}
