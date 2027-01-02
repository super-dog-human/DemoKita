import DemoKitaKit
import SwiftUI

/// 地図の右上の鉛筆から開く投稿の画面
struct ComposeView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var text = ""
    @State private var category = MessageCategory.info
    @State private var sending = false

    var body: some View {
        VStack(spacing: 0) {
            header
            VStack(spacing: compact ? 8 : 12) {
                // キーボードの出ていないときは下まで、出ているときはその上まで伸びる
                field
                    .frame(minHeight: 44, maxHeight: .infinity)
                    .padding(compact ? 8 : 12)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
                    .onValueChange(of: text) { new in
                        if new.count > 100 { text = String(new.prefix(100)) }
                    }
                VStack(alignment: .leading, spacing: 4) {
                    Text(tr("今いる場所にメッセージを投稿できます。"))
                    Text(tr("マップには1時間、タイムラインには終日表示されます。"))
                }
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    // 狭い画面でも、途中で省略しない
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    // 説明の文字を押したときも、下の「キーボードを閉じる」に届くようにする
                    .allowsHitTesting(false)
                if compact {
                    HStack(spacing: 12) {
                        categoryPicker
                        postOnX
                    }
                } else {
                    categoryPicker
                    postOnX
                }
            }
            .padding([.horizontal, .bottom])
            // 入力欄と部品以外を押したら、キーボードを閉じる
            .background(Color.clear.contentShape(Rectangle()).onTapGesture { closeKeyboard() })
            // 閉じて開き直しても、書きかけが残るようにする
            .onAppear {
                guard let draft = model.draft, draft.demoId == model.current?.id else { return }
                text = draft.text
                category = draft.category
            }
            .onDisappear {
                model.draft = model.current.map { MessageDraft(demoId: $0.id, text: text, category: category) }
            }
        }
        .background(Theme.background.ignoresSafeArea())
    }

    /// 標準の見出しは、ボタンがガラス風になり、題も中央からずれることがあるので、自分で描く
    private var header: some View {
        ZStack {
            // 見出しの行を押しても、キーボードを閉じる
            Text(tr("メッセージ"))
                .font(.headline)
                .foregroundColor(Theme.ink)
                .frame(maxWidth: .infinity, minHeight: 60)
                .contentShape(Rectangle())
                .onTapGesture { closeKeyboard() }
                .accessibilityAddTraits(.isHeader)
            HStack {
                Spacer()
                sendButton
            }
            .padding(.horizontal, 16)
        }
        .padding(.top, 4)
    }

    private var sendButton: some View {
        let enabled = !sending && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return Button {
            Task {
                sending = true
                defer { sending = false }
                if await model.post(text: text, category: category) {
                    // 送れたら、下書きは残さない
                    text = ""
                    category = .info
                    announce(tr("投稿しました"))
                    dismiss()
                }
            }
        } label: {
            Text(tr("送信"))
                .font(.subheadline.bold())
                .foregroundColor(enabled ? Theme.onGreen : .white)
                .padding(.horizontal, 18)
                .frame(minHeight: 36)
                .background(Capsule().fill(enabled ? Theme.greenFill : Color.gray.opacity(0.45)))
                // 押せる範囲は 44pt にする
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }

    /// iPod touch などの小さい画面では、キーボードの上に収まるように詰めて並べる
    private var compact: Bool { UIScreen.main.bounds.height < 600 }

    /// 選んだ方を地図のピンと同じ色（情報は緑、緊急は赤）にする。選んでいない方は灰色にして、赤が押しにくく見えないようにする。標準の切り替えは色を分けられないので、ボタンを並べる
    private var categoryPicker: some View {
        HStack(spacing: 8) {
            ForEach(MessageCategory.allCases, id: \.self) { item in
                let selected = category == item
                Button { category = item } label: {
                    Text(item.label)
                        .font(.subheadline.weight(selected ? .bold : .regular))
                        .foregroundColor(selected ? item.onColor : .secondary)
                        .frame(maxWidth: .infinity, minHeight: compact ? 36 : 44)
                        .background(Capsule().fill(selected ? item.color : Color.gray.opacity(0.18)))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }

    /// 書いた内容を X の投稿画面に写す。投稿するかは X の側で決める。下書きは残す
    private var postOnX: some View {
        Button(tr("Xに投稿")) { openURL(xPostURL) }
            .font(.subheadline)
            .frame(minHeight: 44)
            .fixedSize()
            .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    /// X の投稿画面を、本文とハッシュタグを入れた状態で開く URL。
    /// X のアプリがあればアプリで、なければ普段のブラウザで開く
    private var xPostURL: URL {
        // 1 つ目はデモの名前、2 つ目はアプリの名前
        let tags = [model.current?.title, tr("デモきた")].compactMap { $0.flatMap(hashtag) }.joined(separator: " ")
        let body = "\(text.trimmingCharacters(in: .whitespacesAndNewlines))\n\(tags)"
        // 「+」や「&」が本文のまま届くように、英数字以外はすべて符号化する
        let encoded = body.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
        return URL(string: "https://x.com/intent/post?text=\(encoded)")!
    }

    /// ハッシュタグは空白や記号で切れるので、文字と数字以外は「_」にする
    private func hashtag(_ name: String) -> String? {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "_"))
        let tag = name.components(separatedBy: allowed.inverted).filter { !$0.isEmpty }.joined(separator: "_")
        return tag.isEmpty ? nil : "#\(tag)"
    }

    /// 高さいっぱいに伸ばし、どこを押しても入力できる欄
    private var field: some View {
        MessageField(text: $text, label: tr("メッセージ（100文字まで）"))
            .overlay(alignment: .topLeading) {
                if text.isEmpty {
                    Text(tr("メッセージ（100文字まで）")).foregroundStyle(.secondary).padding(.top, 8).padding(.leading, 5)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
    }

    private func closeKeyboard() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
}

/// 画面に載った時点でキーボードを出す入力欄。SwiftUI の入力欄は、シートが出きるまで選べず、
/// キーボードが後から出て欄が縮むので、UIKit の欄を使う
private struct MessageField: UIViewRepresentable {
    @Binding var text: String
    let label: String

    func makeUIView(context: Context) -> FocusingTextView {
        let view = FocusingTextView()
        view.delegate = context.coordinator
        view.font = .preferredFont(forTextStyle: .body)
        view.adjustsFontForContentSizeCategory = true
        view.textColor = .label
        view.backgroundColor = .clear
        view.accessibilityIdentifier = "messageField"
        view.accessibilityLabel = label
        return view
    }

    func updateUIView(_ view: FocusingTextView, context: Context) {
        context.coordinator.parent = self
        // 日本語の変換中に書き換えると、変換が切れる
        if view.text != text, view.markedTextRange == nil { view.text = text }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: MessageField
        init(_ parent: MessageField) { self.parent = parent }
        func textViewDidChange(_ textView: UITextView) { parent.text = textView.text }
    }
}

private final class FocusingTextView: UITextView {
    private var autoFocused = false

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil, !autoFocused else { return }
        autoFocused = true
        DispatchQueue.main.async { [weak self] in _ = self?.becomeFirstResponder() }
    }
}
