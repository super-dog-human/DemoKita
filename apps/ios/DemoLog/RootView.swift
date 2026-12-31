import DemoLogKit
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
            case .map: "globe"
            case .timeline: "list.bullet"
            case .record: "checkmark.seal"
            case .settings: "gearshape"
            }
        }
        /// 選んでいるタブは塗りつぶす。リストには塗りつぶしの絵がない
        var selectedSymbol: String {
            switch self {
            case .map: "globe.asia.australia.fill"
            case .timeline: "list.bullet"
            case .record: "checkmark.seal.fill"
            case .settings: "gearshape.fill"
            }
        }
    }

    @EnvironmentObject private var model: AppModel
    @State private var page = Page.map
    /// タブの下に空ける幅。ホームバーのある端末だけ、バーに重ならない分を空ける
    @State private var bottomSpace: CGFloat = 0

    private var joined: Bool { model.current != nil }

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                // 地図は作り直すと表示していた場所を失うので、隠すだけにする
                MapTab(active: page == .map)
                    .opacity(page == .map ? 1 : 0)
                    .allowsHitTesting(page == .map)
                    .accessibilityHidden(page != .map)
                switch page {
                case .map: EmptyView()
                case .timeline: TimelineTab()
                case .record: RecordTab()
                case .settings: SettingsView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            tabBar
        }
        // タブは下の端まで寄せる（既定の余白より詰める）。キーボードの分は避けたままにする
        .ignoresSafeArea(.container, edges: .bottom)
        // 画面を組み立てている最中に端末の余白を読むと、表示が更新されなくなる
        .onAppear {
            let window = (UIApplication.shared.connectedScenes.first as? UIWindowScene)?.windows.first
            bottomSpace = min(window?.safeAreaInsets.bottom ?? 0, 14)
        }
        .background(Theme.background.ignoresSafeArea())
        // 参加していない状態になったら、使えないタブから移る
        .onValueChange(of: joined) { joined in
            if !joined, page == .timeline { page = .map }
        }
        .errorAlert(enabled: !model.sheetOpen)
    }

    /// タイムラインは、参加していない間は選べない
    private var tabBar: some View {
        VStack(spacing: 0) {
            Rule()
            HStack(spacing: 0) {
                ForEach(Page.allCases, id: \.self) { item in
                    let disabled = item == .timeline && !joined
                    Button { page = item } label: {
                        Image(systemName: page == item ? item.selectedSymbol : item.symbol)
                            .font(.system(size: 21, weight: page == item ? .semibold : .regular))
                            .foregroundColor(page == item ? Theme.green : Theme.muted.opacity(disabled ? 0.35 : 0.85))
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(disabled)
                    .accessibilityLabel(item.title)
                    .accessibilityAddTraits(page == item ? .isSelected : [])
                }
            }
        }
        .padding(.bottom, bottomSpace)
        .background(Theme.background)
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
            .errorAlert(enabled: depth == model.sheetDepth)
            .onAppear {
                model.sheetDepth += 1
                depth = model.sheetDepth
            }
            .onDisappear { model.sheetDepth -= 1 }
    }
}
