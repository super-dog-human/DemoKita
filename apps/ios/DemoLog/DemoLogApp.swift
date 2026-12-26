import DemoLogKit
import SwiftUI

@main
struct DemoLogApp: App {
    init() {
        // iOS 15 はタブの背景が透けて、地図の上で文字が読みにくくなる
        if #unavailable(iOS 16) {
            let appearance = UITabBarAppearance()
            appearance.configureWithDefaultBackground()
            UITabBar.appearance().scrollEdgeAppearance = appearance
        }
    }

    var body: some Scene {
        // SwiftUI は描画用のスレッドからこのクロージャを呼ぶことがあり、メインスレッド限定のままだと落ちる。
        // そのため、どこから呼ばれてもよい形にして、中身は AppRoot に置く
        WindowGroup { @Sendable in
            AppRoot()
        }
    }
}

/// どのスレッドからでも作れるように、何も持たない。状態は AppContent が持つ
private struct AppRoot: View {
    nonisolated init() {}

    var body: some View { AppContent() }
}

/// 同意の前後で画面を切り替える
private struct AppContent: View {
    @StateObject private var model = AppModel()
    @AppStorage("consentedV2") private var consented = false
    @Environment(\.scenePhase) private var phase

    var body: some View {
        if consented {
            RootView()
                .environment(\.locale, AppLanguage.locale)
                .environmentObject(model)
                // 位置の送信は、画面を開いている間だけ
                .task(id: phase == .active) {
                    if phase == .active { await model.run() }
                }
        } else {
            ConsentView { name in
                consented = true
                // 空欄なら変えない。iCloud で引き継いだ名前を消さないため
                if !name.isEmpty { Task { await model.setDisplayName(name) } }
            }
        }
    }
}
