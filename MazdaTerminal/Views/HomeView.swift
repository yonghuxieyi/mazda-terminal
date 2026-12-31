import SwiftUI
import UIKit

/// 首页（1.5 老板验收十条，2026-12-31 16:29 开工）：
/// - 删 AXELA 下整行小字（投屏/单双模/值守话）；状态行删刷新图标
///   与「离线·」前缀，只留上次状态时间+热点名，状态行与背景车图
///   整体上移填空（清单 1/2/3）。
/// - 召唤药丸改可爱小慧贴纸（XiaohuiSticker，Q 版小慧带小狗、无车，
///   抠透明底白边保留），偏右浮在车与服务状态之间高约 120pt，
///   点她进召唤页；绿点连上/灰点没连，不要药丸不要文字，
///   删召唤下小字（清单 4/10）。触控区 120pt ≥44（R07），
///   无障碍标签保留召唤小慧+连接状态。
/// - 服务四卡删小字行四卡等高，圆角 20pt 连续圆角，图标 40→48pt
///   （清单 5/6；圆角同心/连续圆角 R16，命中 ≥44 R07）。
/// - 整体一个背景：深星际蓝渐变铺满整页，不再浅色分组底+560pt 蓝带+
///   hero 渐变三层叠加，下滑无硬边横切（清单 1）。
/// - 车图铺满整页（老板 14:38 定，14:55 改奔驰式）：竖版浅星际蓝
///   三厢、车头向右、车身在上半到中部，渐变上深下浅（顶深星际蓝
///   往下渐浅到浅蓝近白）；去大水印，改小马自达标志满屏平铺
///   （MazdaMark 模板图 APP 层叠加，低透明度往下渐显，参考奔驰
///   EQS 首页小标志平铺）；下半浅色区召唤与服务四图标玻璃和文字
///   调深保可读。
/// - 去白卡，快捷与召唤液态玻璃浮在背景上（清单 3）；按钮主 50/次 44
///   标准尺寸（清单 4，apple-hig-components.md components/buttons.md
///   典型高 44–50pt、命中 ≥44pt，R07）；底部药丸不动。
/// - 服务状态 4 个液态玻璃图标卡一排：CarPlay/CarLife 官方标志单色版、
///   HUD 通用画法、看门狗狗头，绿运行/灰停止/黄未知；指标区取消，
///   运行/内存进标题行右小字，CarLife 手机状态进其小字（清单 5）。
/// - 快捷行全删、只留系统下拉刷新，召唤小慧占满一行（清单 6 修订，
///   老板 14:29 定；控制页车机截图保留）；删麦克风卡（清单 7）。
/// - 排版一屏看完不用下滑：版本号/圆弧标志、AXELA、投屏·单双模、
///   热点·同步小字、车图放大占上半屏、召唤整行、服务四图标，
///   留白均匀分给车图上下（老板 14:29 定）。
/// - 右上角圆弧信号标志 5G/2.4G，绿在线/灰离线，无文字（清单 9）。
/// - AXELA 下小字删除（清单 10）。
/// - 1.8（老板 19:33–19:44 五条）：首页背景改深海军蓝近黑
///   （车图背景重染、车身星际蓝原样保留，车从背景跳出来），
///   服务标题/数值/水印改深底可读配色；召唤连上车图大灯
///   闪两下后常亮打光束、断开熄灭；小慧贴纸连上跳摆、
///   连着轻轻浮动、点按弹一下、断开安静；贴纸整体变色
///   未连轻微降饱和不要太灰、连上彩色饱满+绿光晕，绿点
///   保留呼吸闪。动画与光束观感未真机验（R28）。
/// - 背景满出血、文本交互留安全区+16pt 边距（apple-hig-foundations.md
///   foundations/layout.md，R06/R17）；液态玻璃只进控件层
///   （foundations/liquid-glass.md，R14）。未真机验，标未验（R28）。
/// - 1.9 第 6 条（老板熄火进屋实证：四卡全绿、运行/内存冻结、
///   「上次状态 刚刚」不走字）：首页前台每 12 秒探活控制台
///   （短超时 2.5 秒只试一次，AppState.probeConsole），失败即
///   四卡转橙未知、5G 转灰、运行/内存标「上次」、顶部按真实
///   距上次成功时长走字；回前台立即探一次。缓存绝不冒充实时。
///   出处 apple_hig references/apple-hig-patterns-inputs.md
///   patterns/feedback.md（状态可见、失败给原因、不用颜色单独
///   传达配文字）与 patterns/loading.md（超时与状态文案、
///   不无限加载），R09/R22/R23；橙色取系统橙语义
///   （apple-hig-foundations.md foundations/color.md
///   systemOrange）。未真机验（R28）。
struct HomeView: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject private var relay = RelayClient.shared
    /// 文案走字时钟（1.9 第 6 条）：每 5 秒刷新「上次状态 X 前」
    /// 与新鲜度判定，不靠探活成败才更新文字。
    @State private var now = Date()

    /// 状态新鲜才当实时显示（探活在线且距上次成功 ≤30 秒）。
    private var statusFresh: Bool { state.isStatusFresh(now: now) }
    /// 车灯亮灭（1.8）：连上闪两下后常亮，断开熄。
    @State private var headlightOn = false
    @State private var headlightTask: Task<Void, Never>?
    /// 贴纸动画（1.8）：跳摆/浮动/点按弹一下，整图动画。
    @State private var stickerJump: CGFloat = 0
    @State private var stickerTilt: Double = 0
    @State private var stickerScale: CGFloat = 1
    @State private var stickerFloat: CGFloat = 0
    @State private var dotPulse = false

    private var appVersion: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"]
            as? String ?? "?"
        let b = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
        return "v\(v) (\(b))"
    }

    var body: some View {
        ScrollView {
            VStack(spacing: Space.xl) {
                topBar
                titleBlock
                Spacer(minLength: 120)
                summonRow
                servicesBlock
            }
            .padding(.horizontal, Space.l)
            .padding(.top, Space.m)
            .padding(.bottom, Space.l)
            // 锁宽：内容宽恒等于滚动容器宽，任何子视图不许撑出屏外。
            .containerRelativeFrame([.horizontal, .vertical])
        }
        .background { pageBackdrop }
        .refreshable { await state.refresh() }
        .onAppear {
            relay.appState = state
            if relay.connected { greetConnected() }
        }
        .onChange(of: relay.connected) { _, connected in
            if connected { greetConnected() } else { calmDisconnected() }
        }
        // 定时探活（1.9 第 6 条）：进首页先探一次，之后前台
        // 每 12 秒探一次；切后台暂停探活（省电、不在后台
        // 误判），回前台由下方 scenePhase 立即补探一次。
        .task {
            await state.probeConsole()
            while !Task.isCancelled {
                try? await Task.sleep(
                    nanoseconds: UInt64(AppState.probeInterval
                                        * 1_000_000_000))
                if Task.isCancelled { break }
                // 读实时应用状态判前台（闭包里捕获的 scenePhase
                // 是任务启动时的快照，不随切后台更新）
                if UIApplication.shared.applicationState == .active {
                    await state.probeConsole()
                }
            }
        }
        // 文案走字：每 5 秒推进 now，「X 分钟前」与过期转橙
        // 不等下一次探活结果。
        .task {
            while !Task.isCancelled {
                now = Date()
                try? await Task.sleep(nanoseconds: 5_000_000_000)
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                now = Date()
                Task { await state.probeConsole() }
            }
        }
    }

    /// 整页车图作底（竖版、车头向右、车在上半到中部）。1.9 车图
    /// 竖向渐变：顶部深海军蓝、中间灰蓝、底部近白，海鸥翼水印
    /// 已烘进图里（老板逐版定稿），APP 层不再叠平铺水印防双层。
    /// 背景满出血、内容留安全区（foundations/layout.md，R06）。
    private var pageBackdrop: some View {
        GeometryReader { geo in
            ZStack {
                // 车图整体上移填删小字后的空（1.5 清单 3）：图高放大
                // 10% 并上移 5% 屏高，底部渐变仍铺满不露边。
                Image("AxelaCar")
                    .resizable()
                    .scaledToFill()
                    .frame(width: geo.size.width,
                           height: geo.size.height * 1.1)
                    .offset(y: -geo.size.height * 0.05)
                    .clipped()
                headlightGlow(size: geo.size)
            }
            .clipped()
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    // MARK: - 车灯（1.8 老板 19:39 定）

    /// 大灯在车图中的位置（图片坐标分数，自查预览量得：主大灯
    /// 约 x0.631/y0.404，远侧小灯约 x0.80/y0.41）。按 scaledToFill
    /// 实际裁切换算到屏幕坐标，位置随屏宽高比自适应，未真机验。
    private func imagePoint(_ fx: CGFloat, _ fy: CGFloat,
                            size: CGSize) -> CGPoint {
        let imgW: CGFloat = 945, imgH: CGFloat = 2048
        let frameH = size.height * 1.1
        let scale = max(size.width / imgW, frameH / imgH)
        let dispW = imgW * scale, dispH = imgH * scale
        let originX = (size.width - dispW) / 2
        let originY = (frameH - dispH) / 2 - size.height * 0.05
        return CGPoint(x: originX + fx * dispW, y: originY + fy * dispH)
    }

    @ViewBuilder
    private func headlightGlow(size: CGSize) -> some View {
        if headlightOn {
            let main = imagePoint(0.631, 0.404, size: size)
            let far = imagePoint(0.80, 0.41, size: size)
            ZStack {
                beam(from: main, length: size.width * 0.42, height: 54)
                beam(from: far, length: size.width * 0.30, height: 36)
                glowDot(at: main, radius: 30)
                glowDot(at: far, radius: 20)
            }
            .blendMode(.screen)
            .allowsHitTesting(false)
            .transition(.opacity)
        }
    }

    private func glowDot(at point: CGPoint, radius: CGFloat) -> some View {
        Circle()
            .fill(RadialGradient(
                colors: [.white, Color(red: 1, green: 0.95, blue: 0.8)
                            .opacity(0.55), .clear],
                center: .center, startRadius: 0, endRadius: radius))
            .frame(width: radius * 2, height: radius * 2)
            .position(point)
    }

    private func beam(from point: CGPoint, length: CGFloat,
                      height: CGFloat) -> some View {
        Path { p in
            p.move(to: point)
            p.addLine(to: CGPoint(x: point.x + length,
                                  y: point.y - height / 2))
            p.addLine(to: CGPoint(x: point.x + length,
                                  y: point.y + height / 2))
            p.closeSubpath()
        }
        .fill(LinearGradient(
            colors: [Color(red: 1, green: 0.96, blue: 0.82).opacity(0.5),
                     .clear],
            startPoint: .leading, endPoint: .trailing))
        .blur(radius: 10)
    }

    /// 连上打招呼：车灯闪两下后常亮，贴纸跳起左右摆，绿点呼吸，
    /// 连着轻轻浮动（1.8 第 3/4/5 条，观感未真机验 R28）。
    private func greetConnected() {
        headlightTask?.cancel()
        headlightTask = Task { @MainActor in
            for _ in 0..<2 {
                withAnimation(.easeInOut(duration: 0.16)) {
                    headlightOn = true
                }
                try? await Task.sleep(nanoseconds: 200_000_000)
                withAnimation(.easeInOut(duration: 0.16)) {
                    headlightOn = false
                }
                try? await Task.sleep(nanoseconds: 170_000_000)
                if Task.isCancelled { return }
            }
            withAnimation(.easeInOut(duration: 0.25)) { headlightOn = true }
        }
        withAnimation(.spring(response: 0.32, dampingFraction: 0.45)) {
            stickerJump = -14
            stickerTilt = -6
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) {
            withAnimation(.spring(response: 0.32, dampingFraction: 0.45)) {
                stickerTilt = 6
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.44) {
            withAnimation(.spring(response: 0.4, dampingFraction: 0.6)) {
                stickerJump = 0
                stickerTilt = 0
            }
            stickerFloat = 0
            withAnimation(.easeInOut(duration: 1.6)
                .repeatForever(autoreverses: true)) {
                stickerFloat = -5
            }
            dotPulse = false
            withAnimation(.easeInOut(duration: 1.1)
                .repeatForever(autoreverses: true)) {
                dotPulse = true
            }
        }
    }

    private func calmDisconnected() {
        headlightTask?.cancel()
        withAnimation(.easeInOut(duration: 0.25)) {
            headlightOn = false
            stickerJump = 0
            stickerTilt = 0
            stickerFloat = 0
            dotPulse = false
        }
    }

    private var topBar: some View {
        HStack(spacing: Space.s) {
            Text(appVersion)
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.85))
                .lineLimit(1)
            Spacer(minLength: Space.s)
            // 5G 标志同步探活结果（1.9 第 6 条）：新鲜才绿，
            // 探活失败/过期转灰，不拿缓存信道冒充在线。
            SignalBadge(online: statusFresh,
                        channelText: state.snapshot.hotspotChannel)
        }
    }

    private var titleBlock: some View {
        VStack(spacing: Space.s) {
            Text("AXELA")
                .font(.system(size: 34, design: .serif).italic())
                .tracking(4)
                .lineLimit(1)
                .foregroundStyle(.white)
            // 状态行（1.5 清单 1/2）：删投屏/单双模/值守话整行、
            // 删刷新图标与「离线·」前缀，只留上次状态时间+热点名；
            // 在线与否看右上圆弧标志与服务图标颜色。
            Text("\(lastStatusText) · 热点 \(state.snapshot.hotspotSSID ?? "未知")")
                .font(.caption)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .foregroundStyle(.white.opacity(0.75))
        }
        .frame(maxWidth: .infinity)
    }

    /// 真实距上次成功时长（1.9 第 6 条）：「刚刚」只在新鲜度
    /// 窗口内成立，之后随 now 走字为 X 分钟前/X 小时前，
    /// 不再写死「刚刚」冻结。
    private var lastStatusText: String {
        "上次状态 \(state.lastStatusAgeText(now: now))"
    }


    // MARK: - 召唤小慧贴纸（1.5 清单 4/10）

    /// 两路在线态各表一路、都不拿缓存冒充（1.9 第 6 条）：
    /// 贴纸绿/灰=召唤通道（中转）实际连接态，车熄火后经
    /// 流量仍可连通召唤，故不随车机探活变灰——否则点贴纸
    /// 的连/断动作与显示会对不上；5G 标志与服务四卡=
    /// 车机控制台探活态，探活失败即灰/橙未知。
    private var summonRow: some View {
        HStack {
            Spacer(minLength: 0)
            // 贴纸做开关（1.6 清单 6）：点连再点断+震动，
            // 不跳转配置中心（配置在控制页）。
            Button {
                hapticTick()
                // 点按弹一下（1.8 第 4 条）
                withAnimation(.spring(response: 0.22,
                                      dampingFraction: 0.4)) {
                    stickerScale = 1.12
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
                    withAnimation(.spring(response: 0.3,
                                          dampingFraction: 0.55)) {
                        stickerScale = 1
                    }
                }
                relay.appState = state
                relay.toggle()
            } label: {
                ZStack(alignment: .topTrailing) {
                    // 整体变色（1.8 第 5 条）：未连轻微降饱和不要太灰，
                    // 连上彩色饱满+绿光晕，不只一个小绿点。
                    Image("XiaohuiSticker")
                        .resizable()
                        .scaledToFit()
                        .frame(height: 120)
                        .saturation(relay.connected ? 1.08 : 0.72)
                        .opacity(relay.connected ? 1 : 0.92)
                        .shadow(color: relay.connected
                                ? Color(red: 0.2, green: 0.9, blue: 0.45)
                                    .opacity(0.65)
                                : .clear,
                                radius: relay.connected ? 16 : 0)
                        .animation(.easeInOut(duration: 0.35),
                                   value: relay.connected)
                    Circle()
                        .fill(relay.connected
                              ? Color(red: 0.2, green: 0.85, blue: 0.45)
                              : Color.gray.opacity(0.7))
                        .frame(width: 12, height: 12)
                        .overlay(Circle().stroke(.white, lineWidth: 2))
                        .scaleEffect(relay.connected && dotPulse ? 1.35 : 1)
                        .opacity(relay.connected && dotPulse ? 0.65 : 1)
                        .offset(x: -6, y: 6)
                }
                .scaleEffect(stickerScale)
                .rotationEffect(.degrees(stickerTilt))
                .offset(y: stickerJump + stickerFloat)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("召唤小慧，\(relay.connected ? "已连接" : "未连接")")
            .accessibilityHint(relay.connected ? "点按断开小慧" : "点按召唤小慧")
        }
    }

    // MARK: - 服务状态：4 个液态玻璃图标卡一排

    private var servicesBlock: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                Text("服务状态")
                    .font(.headline)
                    // 1.9 新车图底部近白：标题改深海军蓝保对比
                    // （foundations/color.md 正文 4.5:1，未真机验）
                    .foregroundStyle(Color(red: 0.04, green: 0.10, blue: 0.22))
                Spacer(minLength: Space.s)
                Text(runtimeText)
                    .font(.caption)
                    .foregroundStyle(Color(red: 0.04, green: 0.10, blue: 0.22).opacity(0.72))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            HStack(spacing: Space.m) {
                // 四图标只显示不跳转（1.6 清单 7）
                serviceCard(kind: .carPlay, name: "CarPlay",
                            state: serviceState("carplayDaemon"))
                serviceCard(kind: .carLife, name: "CarLife",
                            state: serviceState("carlifeBridge"))
                serviceCard(kind: .hud, name: "HUD",
                            state: serviceState("hud"))
                serviceCard(kind: .watchdog, name: "看门狗",
                            state: effective(state.snapshot.watchdogState
                                             ?? .unknown))
            }
        }
    }

    private var runtimeText: String {
        let up = state.snapshot.uptimeText ?? "未知"
        let mem = state.snapshot.freeMemoryMB.map { "\($0) MB" } ?? "未知"
        // 过期标「上次」（1.9 第 6 条）：旧运行/内存数不冻结
        // 冒充实时；探活成功整份快照换新后自动去标。
        return statusFresh
            ? "运行 \(up) · 可用内存 \(mem)"
            : "上次：运行 \(up) · 可用内存 \(mem)"
    }

    /// 服务状态语义定清（1.9 第 6 条）：
    /// - 绿=探活连得上且服务在运行；
    /// - 灰=连得上但服务明确停止（状态接口回 0）；
    /// - 橙=未知：连不上控制台/探活超时/状态过期，此时
    ///   服务到底停没停不知道，绝不冒充停止的灰，
    ///   更不拿缓存的绿冒充实时。
    /// 颜色之外卡面文字与无障碍标签同步（运行/未开启/未知），
    /// 不只靠颜色传达（R09，patterns/feedback.md）。
    private func effective(_ s: ServiceState) -> ServiceState {
        statusFresh ? s : .unknown
    }

    private func serviceState(_ id: String) -> ServiceState {
        effective(state.snapshot.services.first { $0.id == id }?.state
                  ?? .unknown)
    }

    private func serviceCard(kind: ServiceIconKind, name: String,
                             state svcState: ServiceState) -> some View {
        let color = stateColor(svcState)
        return VStack(spacing: Space.xs) {
                // 图标 40→48pt（1.5 清单 6）：40pt 坐标系自绘整体放大。
                ServiceIcon(kind: kind, color: color)
                    .scaleEffect(48.0 / 40.0)
                    .frame(width: 48, height: 48)
                Text(name)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(color)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, Space.m)
            // 圆角 20pt 连续圆角（1.5 清单 5，R16）；删小字行后
            // 四卡等高、无占位空行。
            .liquidGlass(cornerRadius: 20,
                         tint: Color(red: 0.10, green: 0.22, blue: 0.45))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name)，\(svcState.label)")
    }

    private func stateColor(_ s: ServiceState) -> Color {
        switch s {
        // 1.8 深海军蓝底上提亮保对比度（未真机验）
        case .running: return Color(red: 0.30, green: 0.92, blue: 0.52)
        case .stopped: return Color(red: 0.68, green: 0.75, blue: 0.88)
        // 未知=橙（系统橙语义，深底提亮保对比，未真机验）
        case .unknown: return Color(red: 1.0, green: 0.60, blue: 0.22)
        }
    }
}

/// 右上角圆弧信号标志（老板参考图定型）：大圆弧开口向下 + 底部 4 圆点
/// 沿弧排，弧内按信道 5G/2.4G，在线绿、离线灰（灰色 5G 占位），
/// 无离线/在线文字，无障碍标签保留。约 44pt，触控区非按钮仅展示。
struct SignalBadge: View {
    var online: Bool
    var channelText: String?

    private var bandText: String {
        guard online, let channelText else { return "5G" }
        return channelText.contains("2.4") ? "2.4G" : "5G"
    }

    private var color: Color {
        online ? Color(red: 0.2, green: 0.85, blue: 0.45)
               : Color.white.opacity(0.55)
    }

    var body: some View {
        ZStack {
            Circle()
                .trim(from: 0.10, to: 0.90)
                .stroke(color, style: StrokeStyle(lineWidth: 3.5,
                                                  lineCap: .round))
                .frame(width: 34, height: 34)
                .rotationEffect(.degrees(90))
            Text(bandText)
                .font(.system(size: bandText.count > 2 ? 9 : 11,
                              weight: .bold, design: .rounded))
                .foregroundStyle(color)
                .offset(y: -2)
            ForEach([45.0, 68.0, 112.0, 135.0], id: \.self) { deg in
                let rad = deg * Double.pi / 180
                Circle()
                    .fill(color)
                    .frame(width: 3.5, height: 3.5)
                    .offset(x: 15 * cos(rad), y: 15 * sin(rad))
            }
        }
        .frame(width: 44, height: 44)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(online ? "已连接，\(bandText)" : "离线")
    }
}

enum ServiceIconKind {
    case carPlay, carLife, hud, watchdog
}

/// 服务图标单色线条版（官方标志简化，随状态变色）：
/// CarPlay 苹果官方断口圆圈+播放三角；CarLife 百度官方 C 形圆弧+
/// 中心圆点；HUD 无官方统一标志，用通用挡风玻璃+向上箭头；
/// 看门狗狗头。40pt 坐标系自绘，未真机验。
struct ServiceIcon: View {
    var kind: ServiceIconKind
    var color: Color

    var body: some View {
        switch kind {
        case .carPlay:
            ZStack {
                Circle()
                    .trim(from: 0.09, to: 0.91)
                    .stroke(color, style: StrokeStyle(lineWidth: 3.2,
                                                      lineCap: .round))
                    .frame(width: 33, height: 33)
                Path { p in
                    p.move(to: CGPoint(x: 16, y: 13))
                    p.addLine(to: CGPoint(x: 27, y: 20))
                    p.addLine(to: CGPoint(x: 16, y: 27))
                    p.closeSubpath()
                }
                .fill(color)
            }
            .frame(width: 40, height: 40)
        case .carLife:
            ZStack {
                Circle()
                    .trim(from: 0.13, to: 0.87)
                    .stroke(color, style: StrokeStyle(lineWidth: 5,
                                                      lineCap: .round))
                    .frame(width: 30, height: 30)
                Circle().fill(color).frame(width: 7, height: 7)
            }
            .frame(width: 40, height: 40)
        case .hud:
            Path { p in
                // 挡风玻璃梯形（开口向下）
                p.move(to: CGPoint(x: 5, y: 32))
                p.addLine(to: CGPoint(x: 11, y: 11))
                p.addLine(to: CGPoint(x: 29, y: 11))
                p.addLine(to: CGPoint(x: 35, y: 32))
                // 向上箭头
                p.move(to: CGPoint(x: 20, y: 28))
                p.addLine(to: CGPoint(x: 20, y: 16))
                p.move(to: CGPoint(x: 14.5, y: 21))
                p.addLine(to: CGPoint(x: 20, y: 15))
                p.addLine(to: CGPoint(x: 25.5, y: 21))
            }
            .stroke(color, style: StrokeStyle(lineWidth: 3,
                                              lineCap: .round,
                                              lineJoin: .round))
            .frame(width: 40, height: 40)
        case .watchdog:
            // 小狗子重画（1.7 第六条，老板嫌太凶眉毛皱着像咬人）：
            // 垂耳圆脸、笑眯眯弯弯眼、小鼻子+微笑嘴，无眉毛无尖角；
            // 与其他三图标同线条粗细、随状态变色。贴纸脚边小狗不动。
            ZStack {
                Path { p in
                    // 左垂耳：从脸侧垂到脸颊下，圆头收尾
                    p.move(to: CGPoint(x: 9.5, y: 13))
                    p.addQuadCurve(to: CGPoint(x: 6, y: 26),
                                   control: CGPoint(x: 4.5, y: 19.5))
                    p.addQuadCurve(to: CGPoint(x: 11, y: 25.5),
                                   control: CGPoint(x: 8, y: 29))
                    // 右垂耳
                    p.move(to: CGPoint(x: 30.5, y: 13))
                    p.addQuadCurve(to: CGPoint(x: 34, y: 26),
                                   control: CGPoint(x: 35.5, y: 19.5))
                    p.addQuadCurve(to: CGPoint(x: 29, y: 25.5),
                                   control: CGPoint(x: 32, y: 29))
                }
                .stroke(color, style: StrokeStyle(lineWidth: 3,
                                                  lineCap: .round,
                                                  lineJoin: .round))
                // 圆脸：横椭圆，比旧圆头更宽更圆
                Ellipse()
                    .stroke(color, lineWidth: 3)
                    .frame(width: 27, height: 23.5)
                    .offset(y: 1)
                Path { p in
                    // 笑眯眯弯弯眼（∩ 形弧，无眉毛）
                    p.move(to: CGPoint(x: 12.5, y: 18.5))
                    p.addQuadCurve(to: CGPoint(x: 16.5, y: 18.5),
                                   control: CGPoint(x: 14.5, y: 15.8))
                    p.move(to: CGPoint(x: 23.5, y: 18.5))
                    p.addQuadCurve(to: CGPoint(x: 27.5, y: 18.5),
                                   control: CGPoint(x: 25.5, y: 15.8))
                    // 微笑嘴
                    p.move(to: CGPoint(x: 16, y: 25.5))
                    p.addQuadCurve(to: CGPoint(x: 24, y: 25.5),
                                   control: CGPoint(x: 20, y: 29.5))
                }
                .stroke(color, style: StrokeStyle(lineWidth: 2.6,
                                                  lineCap: .round,
                                                  lineJoin: .round))
                // 小鼻子
                Ellipse().fill(color).frame(width: 6, height: 4)
                    .offset(y: 3.5)
            }
            .frame(width: 40, height: 40)
        }
    }
}
