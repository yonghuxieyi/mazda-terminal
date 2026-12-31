import SwiftUI

enum AppTab: Int, CaseIterable {
    case control, diagnostics, home, upgrade, terminal
    var title: String {
        switch self {
        case .control: return "控制"
        case .diagnostics: return "诊断"
        case .home: return "首页"
        case .upgrade: return "升级"
        case .terminal: return "小慧" // 2.0 第 7 条老板定：页签名字改小慧
        }
    }
    var symbol: String {
        switch self {
        case .control: return "gearshape"
        case .diagnostics: return "checkmark.circle"
        case .home: return "" // 中间用真马自达标志图，不用 SF Symbol
        case .upgrade: return "arrow.up.circle"
        case .terminal: return "terminal"
        }
    }
}

/// 底部五标签：控制 / 诊断 / 中间真马自达标志=首页 / 升级 / 终端。
///
/// 选型（2026-12-31 改版，老板要求全部按苹果标准）：
/// 用原生 SwiftUI TabView，不再自绘底部栏（R02 优先系统组件，
/// apple_hig/references/APPLE_DESIGN_COMPLIANCE.md）。
/// - iOS 26 上原生 TabView 自动呈现悬浮药丸液态玻璃标签栏
///   （Liquid Glass 只进功能层，R14）；须用 iOS 26 SDK 编译才生效，
///   CI 已切 macos-26（Xcode 26）腿，macos-15 腿为兜底旧外观，未真机验。
/// - 中间首页图标用真马自达标志模板图（Assets/MazdaMark，
///   template-rendering-intent=template），选中态由系统 accent 着色，
///   与 SF Symbol 标签行为一致；无障碍「标签 X，共 Y」由系统播报。
/// - 触控目标、安全区、Home Indicator 避让全部交系统（R06/R07）。
struct RootTabView: View {
    @State private var selected: AppTab = .home
    @EnvironmentObject private var state: AppState

    var body: some View {
        TabView(selection: $selected) {
            ControlView()
                .tabItem { Label(AppTab.control.title,
                                 systemImage: AppTab.control.symbol) }
                .tag(AppTab.control)
            DiagnosticsView()
                .tabItem { Label(AppTab.diagnostics.title,
                                 systemImage: AppTab.diagnostics.symbol) }
                .tag(AppTab.diagnostics)
            HomeView()
                .tabItem {
                    Label {
                        Text(AppTab.home.title)
                    } icon: {
                        Image("MazdaMark")
                    }
                }
                .tag(AppTab.home)
            UpgradeView()
                .tabItem { Label(AppTab.upgrade.title,
                                 systemImage: AppTab.upgrade.symbol) }
                .tag(AppTab.upgrade)
            TerminalView()
                .tabItem {
                    // 2.0 第 7 条（老板定）：终端页签图标改小慧
                    // 头像，名字改「小慧」；选中态绿圈描边+略放大，
                    // 未选轻灰。出处 apple_hig foundations/
                    // icons.md（图标表意一致）与 color.md
                    // （状态不只靠颜色，配描边形状）。未真机验。
                    Label {
                        Text(AppTab.terminal.title)
                    } icon: {
                        Image("XiaohuiSticker")
                            .renderingMode(.original)
                            .resizable()
                            .scaledToFill()
                            .frame(width: selected == .terminal ? 30 : 26,
                                   height: selected == .terminal ? 30 : 26)
                            .clipShape(Circle())
                            .saturation(selected == .terminal ? 1.05 : 0.72)
                            .overlay(Circle().stroke(
                                selected == .terminal
                                    ? Color.green
                                    : Color.secondary.opacity(0.4),
                                lineWidth: selected == .terminal ? 2 : 1))
                    }
                }
                .tag(AppTab.terminal)
        }
        .alert("连不上车机", isPresented: errorPresented) {
            Button("好", role: .cancel) { state.lastError = nil }
        } message: {
            Text(state.lastError ?? "")
        }
        // 批准弹窗（1.9 第 5 条）：苹果标准系统 alert，不自绘卡。
        // 出处 apple_hig references/apple-hig-components.md
        // components/alerts.md：居中模态立即决定、标题简短、
        // 按钮 1–2 个动词化、破坏性按钮不设默认；二元确认用
        // alert 不用动作表（components/action-sheets.md）。R22。
        // 中文标题+后果一句话，英文命令名只小字附末尾；危险级
        // 批准按钮 destructive 红色。挂根视图，任意页都弹；
        // 多条排队逐个批。未真机验。
        .alert(approvalTitle, isPresented: approvalPresented,
               presenting: state.approvals.first) { approval in
            if approval.isDangerous {
                Button("批准执行", role: .destructive) {
                    RelayClient.shared.decideApproval(approval,
                                                      approved: true)
                }
            } else {
                Button("批准") {
                    RelayClient.shared.decideApproval(approval,
                                                      approved: true)
                }
            }
            Button("拒绝", role: .cancel) {
                RelayClient.shared.decideApproval(approval,
                                                  approved: false)
            }
        } message: { approval in
            Text(approvalMessage(approval))
        }
    }

    private var approvalTitle: String {
        state.approvals.first?.chineseTitle ?? "小慧请求批准"
    }

    private var approvalPresented: Binding<Bool> {
        // 只由批准/拒绝/超时移除队列来关弹窗；系统置 false
        // 不当作决定，防请求无声消失。
        Binding(get: { !state.approvals.isEmpty }, set: { _ in })
    }

    private func approvalMessage(_ approval: ApprovalRequest) -> String {
        var lines: [String] = []
        if !approval.detail.isEmpty { lines.append(approval.detail) }
        if !approval.reason.isEmpty { lines.append("理由：\(approval.reason)") }
        if !approval.paramsSummary.isEmpty {
            lines.append(approval.paramsSummary)
        }
        lines.append("（\(approval.title)）")
        return lines.joined(separator: "\n")
    }

    private var errorPresented: Binding<Bool> {
        Binding(get: { state.lastError != nil },
                set: { if !$0 { state.lastError = nil } })
    }
}
