import DemoCounterKit
import SwiftUI

/// 地図の自分の位置から開く投稿の画面
struct ComposeView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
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
                Picker("種類", selection: $category) {
                    ForEach(MessageCategory.allCases, id: \.self) { Text($0.label) }
                }
                .pickerStyle(.segmented)
                Spacer()
            }
            .padding()
            .navigationTitle("投稿")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("送信") {
                        Task {
                            sending = true
                            defer { sending = false }
                            if await model.post(text: text, category: category) { dismiss() }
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
        .halfSheet()
    }

    @ViewBuilder private var field: some View {
        if #available(iOS 16, *) {
            TextField("メッセージ（100文字まで）", text: $text, axis: .vertical)
                .lineLimit(4...8)
        } else {
            TextEditor(text: $text)
                .frame(height: 120)
                .overlay(alignment: .topLeading) {
                    if text.isEmpty {
                        Text("メッセージ（100文字まで）").foregroundStyle(.secondary).padding(.top, 8).padding(.leading, 5)
                            .allowsHitTesting(false)
                    }
                }
        }
    }
}
