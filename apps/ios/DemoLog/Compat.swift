import SwiftUI
import UIKit

// iOS 15 でも動くように、新しい機能を使い分ける

struct Stack<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        if #available(iOS 16, *) {
            NavigationStack { content }
        } else {
            NavigationView { content }.navigationViewStyle(.stack)
        }
    }
}

/// 一覧や地図が空のときの説明
struct EmptyNotice: View {
    var title: String
    var symbol: String
    var text: String

    var body: some View {
        if #available(iOS 17, *) {
            ContentUnavailableView(title, systemImage: symbol, description: Text(text))
        } else {
            VStack(spacing: 8) {
                Image(systemName: symbol).font(.system(size: 40)).foregroundStyle(.secondary)
                Text(title).font(.title3.bold())
                Text(text).foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)
            .padding()
        }
    }
}

/// 画面が閉じるだけの操作は、結果を VoiceOver で読み上げる
@MainActor func announce(_ text: String) {
    Task {
        // 閉じる動きの読み上げに、打ち消されないようにする
        try? await Task.sleep(nanoseconds: 700_000_000)
        UIAccessibility.post(notification: .announcement, argument: text)
    }
}

/// 引っ張って更新している途中で別のタブに移ると、戻ったときに、くるくるが止まったまま残ることがある
private struct RefreshResetter: UIViewRepresentable {
    final class Probe: UIView {
        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil else { return }
            // 一覧が画面に戻ってから探す
            DispatchQueue.main.async { [weak self] in
                guard let window = self?.window else { return }
                Probe.reset(in: window)
            }
        }

        private static func reset(in view: UIView) {
            if let list = view as? UIScrollView, let control = list.refreshControl {
                control.endRefreshing()
                // 下にずれたままなら、先頭に戻す
                let top = -list.adjustedContentInset.top
                if list.contentOffset.y < top { list.contentOffset.y = top }
            }
            view.subviews.forEach(reset)
        }
    }

    func makeUIView(context: Context) -> Probe { Probe() }

    func updateUIView(_ view: Probe, context: Context) {}
}

extension View {
    /// 別のタブから戻ったときに、残っている更新の表示を片付ける。`refreshable` を付けた一覧に使う
    func resetsRefreshOnReturn() -> some View {
        background(RefreshResetter())
    }

    /// シートの上端につまみを出す。iOS 15 は出せない
    @ViewBuilder func dragIndicator() -> some View {
        if #available(iOS 16, *) {
            presentationDragIndicator(.visible)
        } else {
            self
        }
    }

    /// 半分の高さで開くシート。iOS 15 では全体で開く
    @ViewBuilder func halfSheet() -> some View {
        if #available(iOS 16, *) {
            presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
        } else {
            self
        }
    }

    /// iOS 15 の一覧は、大きな見出しを隠すとステータスバーのすぐ下から始まるので、間を空ける
    @ViewBuilder func topSpaceOnOldSystems() -> some View {
        if #available(iOS 16, *) {
            self
        } else {
            // 空けた所も、一覧と同じ色にする
            padding(.top, 1).background(Color(UIColor.systemGroupedBackground).ignoresSafeArea())
        }
    }

    @ViewBuilder func dismissesKeyboardOnScroll() -> some View {
        if #available(iOS 16, *) {
            scrollDismissesKeyboard(.immediately)
        } else {
            self
        }
    }

    /// TextEditor の地の色を消して、後ろの角丸の枠を見せる。iOS 15 では、起動時に指定して消す
    @ViewBuilder func hidesEditorBackground() -> some View {
        if #available(iOS 16, *) {
            scrollContentBackground(.hidden)
        } else {
            self
        }
    }

    @ViewBuilder func onValueChange<Value: Equatable>(of value: Value, perform: @escaping (Value) -> Void) -> some View {
        if #available(iOS 17, *) {
            onChange(of: value) { _, new in perform(new) }
        } else {
            onChange(of: value, perform: perform)
        }
    }
}
