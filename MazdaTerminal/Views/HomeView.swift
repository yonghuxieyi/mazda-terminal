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
struct HomeView: View {
    @EnvironmentObject private var state: AppState
    @ObservedObject private var relay = RelayClient.shared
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
    }

    /// 整页车图作底（竖版、车头向右、车在上半到中部）。1.8 背景
    /// 重染深海军蓝近黑渐变（原中间亮蓝与车身星际蓝同色糊在一起，
    /// 老板 19:36 指出），车身星际蓝原像素保留、车跳出来；小马自达
    /// 标志满屏平铺 APP 层叠加：白色低透明度往下渐显，深底上可读。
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
                smallMarkPattern(size: geo.size)
            }
            .clipped()
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    /// 小标志平铺：约 56×50pt 网格、隔行错位，白色透明度
    /// 0.04→0.10 往下渐显（1.8 深海军蓝底，深蓝标志已看不见）。
    private func smallMarkPattern(size: CGSize) -> some View {
        let stepX: CGFloat = 56
        let stepY: CGFloat = 50
        let cols = Int(size.width / stepX) + 2
        let rows = Int(size.height / stepY) + 2
        return ZStack {
            ForEach(0..<rows, id: \.self) { row in
                ForEach(0..<cols, id: \.self) { col in
                    let x = CGFloat(col) * stepX
                        + (row % 2 == 0 ? 0 : stepX / 2)
                    let y = CGFloat(row) * stepY
                    let t = min(max(y / max(size.height, 1), 0), 1)
                    Image("MazdaMark")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 22)
                        .foregroundStyle(markColor(t: t))
                        .position(x: x, y: y)
                }
            }
        }
    }

    private func markColor(t: CGFloat) -> Color {
        Color.white.opacity(0.04 + 0.06 * t)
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
            SignalBadge(online: state.isOnline,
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

    private var lastStatusText: String {
        if state.isOnline { return "上次状态 刚刚" }
        if let date = state.snapshot.capturedAt {
            let f = DateFormatter()
            f.dateFormat = "M月d日 HH:mm"
            return "上次状态 \(f.string(from: date))"
        }
        return "上次状态 未知"
    }


    // MARK: - 召唤小慧贴纸（1.5 清单 4/10）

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
                    .foregroundStyle(.white)
                Spacer(minLength: Space.s)
                Text(runtimeText)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.72))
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
        return "运行 \(up) · 可用内存 \(mem)"
    }

    /// 离线时不拿缓存状态冒充：统一未知（黄），与右上角灰标志一致。
    private func effective(_ s: ServiceState) -> ServiceState {
        state.isOnline ? s : .unknown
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
        case .unknown: return Color(red: 1.0, green: 0.74, blue: 0.28)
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
