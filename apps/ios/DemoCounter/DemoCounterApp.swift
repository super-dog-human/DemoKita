import SwiftUI

@main
struct DemoCounterApp: App {
    @State private var model = AppModel()
    @AppStorage("consented") private var consented = false
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            if consented {
                RootView()
                    .environment(model)
                    // 位置の送信は、画面を開いている間だけ
                    .task(id: phase == .active) {
                        if phase == .active { await model.run() }
                    }
            } else {
                ConsentView { consented = true }
            }
        }
    }
}
