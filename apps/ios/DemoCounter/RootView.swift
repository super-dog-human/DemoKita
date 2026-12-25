import SwiftUI

struct RootView: View {
    private enum Page { case map, timeline, record, settings }

    @Environment(AppModel.self) private var model
    @State private var page = Page.map

    private var joined: Bool { model.current != nil }

    var body: some View {
        tabs
            // 参加していない状態になったら、使えないタブから移る
            .onChange(of: joined) { _, joined in
                if !joined, page == .timeline { page = .map }
            }
            .errorAlert(enabled: !model.sheetOpen)
    }

    /// タイムラインは、参加していない間は選べない
    @ViewBuilder private var tabs: some View {
        if #available(iOS 18.4, *) {
            TabView(selection: $page) {
                Tab("マップ", systemImage: "map", value: Page.map) { MapTab() }
                Tab("タイムライン", systemImage: "list.bullet", value: Page.timeline) { TimelineTab() }
                    .disabled(!joined)
                Tab("参加記録", systemImage: "clock.arrow.circlepath", value: Page.record) { RecordTab() }
                Tab("設定", systemImage: "gearshape", value: Page.settings) { SettingsView() }
            }
        } else {
            // 古い iOS ではタブを無効の見た目にできないため、選べないようにするだけにする
            TabView(selection: Binding(get: { page }, set: { if $0 != .timeline || joined { page = $0 } })) {
                MapTab().tabItem { Label("マップ", systemImage: "map") }.tag(Page.map)
                TimelineTab().tabItem { Label("タイムライン", systemImage: "list.bullet") }.tag(Page.timeline)
                RecordTab().tabItem { Label("参加記録", systemImage: "clock.arrow.circlepath") }.tag(Page.record)
                SettingsView().tabItem { Label("設定", systemImage: "gearshape") }.tag(Page.settings)
            }
        }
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
