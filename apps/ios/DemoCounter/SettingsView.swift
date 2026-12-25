import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var name = ""
    @State private var nameSaved = false
    @State private var hideCount = false
    /// 読み込みが終わるまでは、切り替えを保存しない
    @State private var loaded = false
    @State private var confirmingDelete = false

    var body: some View {
        NavigationStack {
            List {
                Section("表示名") {
                    TextField("空欄なら主権者", text: $name)
                    Button(nameSaved ? "保存しました" : "保存") {
                        Task { nameSaved = await model.setDisplayName(name) }
                    }
                    .onChange(of: name) { nameSaved = false }
                }
                Section {
                    Toggle("参加回数を隠す", isOn: Binding(get: { hideCount }, set: { hidden in
                        hideCount = hidden
                        Task { if !(await model.setHideDemoCount(hidden)) { hideCount = !hidden } }
                    }))
                    .disabled(!loaded)
                } footer: {
                    Text("メッセージの名前の後ろに表示される、参加したデモの数を隠します。投稿済みのメッセージにも反映されます。")
                }
                Section {
                    NavigationLink("地図の見た目") { MapAppearanceView() }
                }
                Section {
                    Link("お問い合わせ", destination: URL(string: "https://democounter.jp")!)
                    Button("退会する", role: .destructive) { confirmingDelete = true }
                }
            }
            .navigationTitle("設定")
            .scrollDismissesKeyboard(.immediately)
            .task {
                guard let profile = await model.profile() else { return }
                name = profile.displayName ?? ""
                hideCount = profile.hideDemoCount
                loaded = true
            }
            .confirmationDialog("退会すると、参加履歴と投稿が削除され、元に戻せません。", isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button("退会する", role: .destructive) { Task { await model.deleteAccount() } }
            }
        }
    }
}
