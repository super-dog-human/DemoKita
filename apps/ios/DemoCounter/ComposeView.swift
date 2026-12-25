import DemoCounterKit
import SwiftUI

/// 地図の自分の位置から開く投稿の画面
struct ComposeView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var category = MessageCategory.info
    @State private var sending = false
    @FocusState private var typing: Bool

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                TextField("メッセージ（100文字まで）", text: $text, axis: .vertical)
                    .lineLimit(4...8)
                    .padding(12)
                    .background(.background, in: RoundedRectangle(cornerRadius: 12))
                    .focused($typing)
                    .accessibilityIdentifier("messageField")
                    .onChange(of: text) { _, new in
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
            .onAppear { typing = true }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}
