import DemoCounterKit
import SwiftUI

@main
struct DemoCounterApp: App {
    @StateObject private var model = AppModel()
    @AppStorage("consentedV2") private var consented = false
    @Environment(\.scenePhase) private var phase

    init() {
        // iOS 15 はタブの背景が透けて、地図の上で文字が読みにくくなる
        if #unavailable(iOS 16) {
            let appearance = UITabBarAppearance()
            appearance.configureWithDefaultBackground()
            UITabBar.appearance().scrollEdgeAppearance = appearance
        }
    }

    var body: some Scene {
        WindowGroup {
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
}
