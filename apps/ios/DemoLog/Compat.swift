import SwiftUI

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

extension View {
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

    @ViewBuilder func onValueChange<Value: Equatable>(of value: Value, perform: @escaping (Value) -> Void) -> some View {
        if #available(iOS 17, *) {
            onChange(of: value) { _, new in perform(new) }
        } else {
            onChange(of: value, perform: perform)
        }
    }
}
