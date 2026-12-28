import DemoLogKit
import SwiftUI

/// 地図の右上の鉛筆から開く投稿の画面
struct ComposeView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var text = ""
    @State private var category = MessageCategory.info
    @State private var sending = false
    @FocusState private var typing: Bool

    var body: some View {
        Stack {
            VStack(spacing: 12) {
                field
                    .padding(12)
                    .background(.background, in: RoundedRectangle(cornerRadius: 12))
                    .focused($typing)
                    .accessibilityIdentifier("messageField")
                    .onValueChange(of: text) { new in
                        if new.count > 100 { text = String(new.prefix(100)) }
                    }
                // 入力欄が伸びても下の部品が動かないように、下に寄せる
                Spacer(minLength: 0)
                VStack(alignment: .leading, spacing: 4) {
                    Text(tr("今いる場所にメッセージを投稿できます。"))
                    Text(tr("地図には1時間表示します。タイムラインには当日中残ります。"))
                }
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Picker(tr("種類"), selection: $category) {
                    ForEach(MessageCategory.allCases, id: \.self) { Text($0.label) }
                }
                .pickerStyle(.segmented)
                // 書いた内容を X の投稿画面に写す。投稿するかは X の側で決める。下書きは残す
                Button(tr("Xに投稿")) { openURL(xPostURL) }
                    .font(.subheadline)
                    .frame(minHeight: 44)
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding()
            .navigationTitle(tr("メッセージ"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("送信")) {
                        Task {
                            sending = true
                            defer { sending = false }
                            if await model.post(text: text, category: category) {
                                announce(tr("投稿しました"))
                                dismiss()
                            }
                        }
                    }
                    .disabled(sending || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            // 画面が出きる前は、キーボードを出せない版がある
            .task {
                try? await Task.sleep(nanoseconds: 500_000_000)
                typing = true
            }
        }
    }

    /// X の投稿画面を、本文とハッシュタグを入れた状態で開く URL。
    /// X のアプリがあればアプリで、なければ普段のブラウザで開く
    private var xPostURL: URL {
        // 1 つ目はデモの名前、2 つ目はアプリの名前
        let tags = [model.current?.title, "デモろぐ"].compactMap { $0.flatMap(hashtag) }.joined(separator: " ")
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

    @ViewBuilder private var field: some View {
        if #available(iOS 16, *) {
            TextField(tr("メッセージ（100文字まで）"), text: $text, axis: .vertical)
                .lineLimit(4...8)
        } else {
            TextEditor(text: $text)
                .accessibilityLabel(tr("メッセージ（100文字まで）"))
                .frame(height: 120)
                .overlay(alignment: .topLeading) {
                    if text.isEmpty {
                        Text(tr("メッセージ（100文字まで）")).foregroundStyle(.secondary).padding(.top, 8).padding(.leading, 5)
                            .allowsHitTesting(false)
                    }
                }
        }
    }
}
