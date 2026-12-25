import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        TabView {
            MapTab().tabItem { Label("マップ", systemImage: "map") }
            TimelineTab().tabItem { Label("タイムライン", systemImage: "list.bullet") }
            RecordTab().tabItem { Label("参加記録", systemImage: "checkmark.circle") }
        }
        .errorAlert(enabled: !model.sheetOpen)
    }
}

extension View {
    /// アプリ全体のお知らせ。表示中の一番手前の画面だけを有効にする
    func errorAlert(enabled: Bool = true) -> some View {
        modifier(ErrorAlert(enabled: enabled))
    }

    /// シートの中身に付ける
    func sheetContent() -> some View {
        modifier(SheetContent())
    }
}

private struct ErrorAlert: ViewModifier {
    @Environment(AppModel.self) private var model
    let enabled: Bool

    func body(content: Content) -> some View {
        content.alert("お知らせ", isPresented: Binding(
            get: { enabled && model.errorMessage != nil },
            set: { if !$0 { model.errorMessage = nil } })
        ) {
            Button("閉じる", role: .cancel) {}
        } message: {
            Text(model.errorMessage ?? "")
        }
    }
}

private struct SheetContent: ViewModifier {
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        content
            .errorAlert()
            .onAppear { model.sheetOpen = true }
            .onDisappear { model.sheetOpen = false }
    }
}
