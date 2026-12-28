import DemoLogKit
import SwiftUI

struct RootView: View {
    private enum Page { case map, timeline, record, settings }

    @EnvironmentObject private var model: AppModel
    @State private var page = Page.map

    /// タブの見た目を描き直す必要がある
    @State private var tabOutdated = false

    private var joined: Bool { model.current != nil }

    var body: some View {
        tabs
            // 参加していない状態になったら、使えないタブから移る
            .onValueChange(of: joined) { joined in
                if !joined, page == .timeline { page = .map }
                tabOutdated = true
                refreshTimelineTab()
            }
            // 言語を変えたら、タブの文字も描き直す
            .onValueChange(of: model.language) { _ in
                tabOutdated = true
                refreshTimelineTab()
            }
            // 参加はシートの中で行うので、閉じた後にもタブの見た目を合わせる
            .onValueChange(of: model.sheetOpen) { _ in refreshTimelineTab() }
            .onValueChange(of: page) { _ in refreshTimelineTab() }
            .onAppear { refreshTimelineTab() }
            .errorAlert(enabled: !model.sheetOpen)
    }

    /// iOS 27 では、無効の指定を変えてもタブの見た目が変わらないことがある
    private func refreshTimelineTab() {
        guard #available(iOS 18.4, *) else {
            // 古い iOS は描き直しても動かないので、毎回合わせる
            Task { setOldTimelineTab() }
            return
        }
        // 描き直すとタブが一瞬動くので、参加の状態が変わったときだけにする
        guard tabOutdated else { return }
        if !model.sheetOpen { tabOutdated = false }
        Task { setTimelineTab(enabled: model.current != nil) }
    }

    private var tabController: UITabBarController? {
        func find(_ controller: UIViewController) -> UITabBarController? {
            controller as? UITabBarController ?? controller.children.lazy.compactMap(find).first
        }
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
        return windows.compactMap(\.rootViewController).lazy.compactMap(find).first
    }

    /// 古い iOS では、押してから打ち消すと画面が一瞬切り替わるので、タブの項目を押せなくする
    private func setOldTimelineTab() {
        guard let items = tabController?.tabBar.items, items.count > 1 else { return }
        items[1].isEnabled = model.current != nil
    }

    private func setTimelineTab(enabled: Bool) {
        guard #available(iOS 18.4, *) else { return }
        guard let tabs = tabController?.tabs, tabs.count > 1 else { return }
        let tab = tabs[1]
        tab.isEnabled = enabled
        // 有効・無効を変えただけでは描き直されないので、文字とアイコンを一瞬だけ差し替える
        tab.title = tr("タイムライン") + " "
        tab.image = UIImage(systemName: "list.dash")
        Task {
            try? await Task.sleep(nanoseconds: 100_000_000)
            tab.title = tr("タイムライン")
            tab.image = UIImage(systemName: "list.bullet")
        }
    }

    /// タイムラインは、参加していない間は選べない
    @ViewBuilder private var tabs: some View {
        if #available(iOS 18.4, *) {
            TabView(selection: $page) {
                Tab(tr("マップ"), systemImage: "map", value: Page.map) { MapTab() }
                Tab(tr("タイムライン"), systemImage: "list.bullet", value: Page.timeline) { TimelineTab() }
                    .disabled(!joined)
                Tab(tr("参加履歴"), systemImage: "megaphone", value: Page.record) { RecordTab() }
                Tab(tr("設定"), systemImage: "gearshape", value: Page.settings) { SettingsView() }
            }
        } else {
            // 無効の見た目は setOldTimelineTab で付ける。選べないようにするのは、ここでも行う
            TabView(selection: Binding(get: { page }, set: { if $0 != .timeline || joined { page = $0 } })) {
                MapTab().tabItem { Label(tr("マップ"), systemImage: "map") }.tag(Page.map)
                TimelineTab().tabItem { Label(tr("タイムライン"), systemImage: "list.bullet") }.tag(Page.timeline)
                RecordTab().tabItem { Label(tr("参加履歴"), systemImage: "megaphone") }.tag(Page.record)
                SettingsView().tabItem { Label(tr("設定"), systemImage: "gearshape") }.tag(Page.settings)
            }
        }
    }
}

extension View {
    /// アプリ全体のエラー。表示中の一番手前の画面だけを有効にする
    func errorAlert(enabled: Bool = true) -> some View {
        modifier(ErrorAlert(enabled: enabled))
    }

    /// シートの中身に付ける
    func sheetContent() -> some View {
        modifier(SheetContent())
    }
}

private struct ErrorAlert: ViewModifier {
    @EnvironmentObject private var model: AppModel
    let enabled: Bool

    func body(content: Content) -> some View {
        content.alert(tr("エラー"), isPresented: Binding(
            get: { enabled && model.errorMessage != nil },
            set: { if !$0 { model.errorMessage = nil } })
        ) {
            Button(tr("閉じる"), role: .cancel) {}
        } message: {
            Text(model.errorMessage ?? "")
        }
    }
}

private struct SheetContent: ViewModifier {
    @EnvironmentObject private var model: AppModel
    /// このシートが何枚目か
    @State private var depth = 0

    func body(content: Content) -> some View {
        content
            .errorAlert(enabled: depth == model.sheetDepth)
            .onAppear {
                model.sheetDepth += 1
                depth = model.sheetDepth
            }
            .onDisappear { model.sheetDepth -= 1 }
    }
}
