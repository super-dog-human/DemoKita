import DemoCounterKit
import SwiftUI

struct RecordTab: View {
    @Environment(AppModel.self) private var model
    @State private var name = ""
    @State private var nameSaved = false
    @State private var confirmingDelete = false

    var body: some View {
        NavigationStack {
            List {
                Section("今日のデモ") {
                    if model.today.isEmpty { Text("今日のデモはありません").foregroundStyle(.secondary) }
                    ForEach(model.today) { demo in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(demo.title).font(.headline)
                            Text(demo.startAt, format: .dateTime.hour().minute()).foregroundStyle(.secondary)
                            if model.hasJoined(demo) {
                                Label("参加認証しました", systemImage: "checkmark.seal.fill").foregroundStyle(.green)
                            } else {
                                Button("このデモに参加") { Task { await model.join(demo) } }
                                    .buttonStyle(.borderedProminent)
                                    .disabled(model.busy)
                                    .accessibilityIdentifier("join")
                            }
                        }
                    }
                }
                Section("参加履歴") {
                    if model.history.isEmpty { Text("まだありません").foregroundStyle(.secondary) }
                    ForEach(model.history) { item in
                        LabeledContent(item.title) {
                            Text(item.joinedAt, format: .dateTime.year().month().day().hour().minute())
                        }
                    }
                }
                Section("表示名") {
                    TextField("空欄なら匿名", text: $name)
                    Button(nameSaved ? "保存しました" : "保存") {
                        Task { nameSaved = await model.setDisplayName(name) }
                    }
                    .onChange(of: name) { nameSaved = false }
                }
                Section {
                    Link("お問い合わせ", destination: URL(string: "https://democounter.jp")!)
                    Button("退会する", role: .destructive) { confirmingDelete = true }
                }
            }
            .navigationTitle("参加記録")
            .refreshable { await model.refresh() }
            .confirmationDialog("退会すると、参加履歴と投稿が削除され、元に戻せません。", isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button("退会する", role: .destructive) { Task { await model.deleteAccount() } }
            }
        }
    }
}
