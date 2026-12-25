import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var nameSaved = false
    @State private var confirmingDelete = false

    var body: some View {
        NavigationStack {
            List {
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
            .navigationTitle("設定")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("閉じる") { dismiss() } }
            .confirmationDialog("退会すると、参加履歴と投稿が削除され、元に戻せません。", isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button("退会する", role: .destructive) { Task { await model.deleteAccount() } }
            }
        }
    }
}
