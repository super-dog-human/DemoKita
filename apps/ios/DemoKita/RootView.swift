import DemoKitaKit
import SwiftUI

struct RootView: View {
    enum Page: CaseIterable {
        case map, timeline, record, settings

        var title: String {
            switch self {
            case .map: tr("マップ")
            case .timeline: tr("タイムライン")
            case .record: tr("参加履歴")
            case .settings: tr("設定")
            }
        }

        var symbol: String {
            switch self {
            case .map: "map"
            case .timeline: "list.bullet"
            case .record: "checkmark.seal"
            case .settings: "gearshape"
            }
        }
        /// 選んでいるタブは塗りつぶす。リストには塗りつぶしの絵がない
        var selectedSymbol: String {
            switch self {
            case .map: "map.fill"
            case .timeline: "list.bullet"
            case .record: "checkmark.seal.fill"
            case .settings: "gearshape.fill"
            }
        }
    }

    @EnvironmentObject private var model: AppModel
    @State private var page = Page.map
    /// 地図の画面で、地図のタブがもう一度押された回数
    @State private var mapReselected = 0
    @State private var systemDark = MapSettings.systemDark
    private var mapSettings = MapSettings()

    /// ステータスバーの文字を白くするか。地図の画面では地図の明るさに、ほかでは端末の設定に合わせる
    private var lightStatusBar: Bool {
        page == .map && !model.sheetOpen ? mapSettings.isDark(systemDark: systemDark) : systemDark
    }

    private var joined: Bool { model.current != nil }

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                // 地図は作り直すと表示していた場所を失うので、隠すだけにする
                MapTab(active: page == .map, systemDark: systemDark, reselected: mapReselected)
                    .opacity(page == .map ? 1 : 0)
                    .allowsHitTesting(page == .map)
                    .accessibilityHidden(page != .map)
                switch page {
                case .map: EmptyView()
                case .timeline: TimelineTab()
                case .record: RecordTab()
                case .settings: SettingsView(cachedName: model.cachedProfile?.displayName)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            tabBar
        }
        .background(Theme.background.ignoresSafeArea())
        // 参加していない状態になったら、使えないタブから移る
        .onValueChange(of: joined) { joined in
            if !joined, page == .timeline { page = .map }
        }
        .onValueChange(of: model.mapRequest?.id) { _ in page = .map }
        .errorAlert(enabled: !model.sheetOpen)
        // 画面の配色を固定していると切り替わりの通知が来ないので、ときどき読む。
        // この画面は位置が変わるたびに作り直されるので、作り直しで止まらない task を使う
        .task {
            while !Task.isCancelled {
                systemDark = MapSettings.systemDark
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
        }
        // ステータスバーの文字の色は画面の配色で決まるので、そちらは切り替えつつ、中身は端末の設定に合わせる
        .environment(\.colorScheme, systemDark ? .dark : .light)
        .preferredColorScheme(lightStatusBar ? .dark : .light)
    }

    /// タイムラインは、参加していない間は選べない
    private var tabBar: some View {
        VStack(spacing: 0) {
            Rule()
            HStack(spacing: 0) {
                ForEach(Page.allCases, id: \.self) { item in
                    let disabled = item == .timeline && !joined
                    Button {
                        if item == .map, page == .map { mapReselected += 1 }
                        page = item
                    } label: {
                        Image(systemName: page == item ? item.selectedSymbol : item.symbol)
                            .font(.system(size: 21, weight: page == item ? .semibold : .regular))
                            .foregroundColor(page == item ? Theme.green : Theme.muted.opacity(disabled ? 0.35 : 0.85))
                            .frame(maxWidth: .infinity, minHeight: 52)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(disabled)
                    .accessibilityLabel(item.title)
                    .accessibilityAddTraits(page == item ? .isSelected : [])
                }
            }
        }
        .background(Theme.background.ignoresSafeArea(edges: .bottom))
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
            .accentColor(Theme.green)
            // 開いた元の画面の配色が残ることがあるので、端末の設定を渡し直す
            .environment(\.colorScheme, MapSettings.systemDark ? .dark : .light)
            .errorAlert(enabled: depth == model.sheetDepth)
            .onAppear {
                model.sheetDepth += 1
                depth = model.sheetDepth
            }
            .onDisappear { model.sheetDepth -= 1 }
    }
}
