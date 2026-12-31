import SwiftUI

@main
struct MazdaTerminalApp: App {
    @StateObject private var state = AppState()

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .environmentObject(state)
                // 深浅色跟随系统（hero 除外，hero 为定稿固定深色渐变）
                .task { await state.refresh() }
        }
    }
}
