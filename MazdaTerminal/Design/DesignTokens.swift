import SwiftUI

/// 设计数值出处（双技能 references，未真机验，标未验）：
/// - 触控目标 ≥44×44pt：apple_hig/references/APPLE_DESIGN_COMPLIANCE.md R07；
///   apple-hig-components.md「按钮/控件」命中区 ≥44pt。
/// - 间距阶梯 4/8/12/16/20/24/32/44，标准 8、分区 16–20：同文件 R17。
/// - 字号阶梯 largeTitle 34 / title2 22 / body 17 / footnote 13：同文件 R18；
///   正文优先用系统文本样式（Dynamic Type），不硬编码字号
///   （apple-hig-foundations.md 非协商规则 5）。hero 品牌字为定稿示意例外。
/// - 语义色、深浅成对：apple-hig-foundations.md 非协商规则 3、4。
///   hero 深色渐变是定稿固定样式，不随系统深浅色（任务已定方案）。
enum Space {
    static let xs: CGFloat = 4
    static let s: CGFloat = 8
    static let m: CGFloat = 12
    static let l: CGFloat = 16
    static let xl: CGFloat = 20
    static let xxl: CGFloat = 24
    static let xxxl: CGFloat = 32
    static let touch: CGFloat = 44 // R07 最小触控，次按钮高
    static let primaryButton: CGFloat = 50 // buttons.md 典型高 44–50pt，主按钮取 50
}

enum Radius {
    static let card: CGFloat = 16
    static let hero: CGFloat = 24
    static let control: CGFloat = 12
}

enum Palette {
    /// 星际蓝（自绘形象用色，近似示意图 #2e4f8f，非官方色卡，未验）
    static let axelaBlue = Color(red: 0.18, green: 0.31, blue: 0.56)
    static let axelaBlueLight = Color(red: 0.35, green: 0.52, blue: 0.78)
    // 1.3 老板定：背景色与车身颜色互换——背景深星际蓝渐变，
    // 车图漆面提亮为浅钢蓝并渐隐融进背景，整体一个背景无硬边。
    static let heroTop = Color(red: 0.04, green: 0.11, blue: 0.22)      // #0a1c38 深星际蓝
    static let heroMid = Color(red: 0.12, green: 0.21, blue: 0.36)      // #1f365b 与车图底色同调
    static let heroLow = Color(red: 0.16, green: 0.29, blue: 0.46)      // #2a4a75
    static let heroBottom = Color(red: 0.11, green: 0.23, blue: 0.39)   // #1d3a63 深星际蓝，1.4 整页一个背景不再渐隐到浅色分组底
    static let ok = Color.green
    static let warn = Color.orange
    static let bad = Color.red
}
