import SwiftUI

enum AppTab: Int, CaseIterable {
    case control, diagnostics, home, upgrade, terminal
    var title: String {
        switch self {
        case .control: return "控制"
        case .diagnostics: return "诊断"
        case .home: return "首页"
        case .upgrade: return "升级"
        case .terminal: return "终端"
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
                .tabItem { Label(AppTab.terminal.title,
                                 systemImage: AppTab.terminal.symbol) }
                .tag(AppTab.terminal)
        }
        .alert("连不上车机", isPresented: errorPresented) {
            Button("好", role: .cancel) { state.lastError = nil }
        } message: {
            Text(state.lastError ?? "")
        }
    }

    private var errorPresented: Binding<Bool> {
        Binding(get: { state.lastError != nil },
                set: { if !$0 { state.lastError = nil } })
    }
}
