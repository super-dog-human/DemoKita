import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var name = ""
    @State private var nameSaved = false
    @State private var hideCount = false
    /// 読み込みが終わるまでは、切り替えを保存しない
    @State private var loaded = false
    @State private var confirmingDelete = false
    private var map = MapSettings()

    var body: some View {
        Stack {
            List {
                Section("表示名") {
                    TextField("主権者", text: $name)
                    Button(nameSaved ? "保存しました" : "保存") {
                        Task { nameSaved = await model.setDisplayName(name) }
                    }
                    .onValueChange(of: name) { _ in nameSaved = false }
                }
                Section {
                    Toggle("参加回数を隠す", isOn: Binding(get: { hideCount }, set: { hidden in
                        hideCount = hidden
                        Task { if !(await model.setHideDemoCount(hidden)) { hideCount = !hidden } }
                    }))
                    .disabled(!loaded)
                } footer: {
                    Text("メッセージの名前の後ろに表示される、参加したデモの数を隠し、（？）と表示します。投稿済みのメッセージにも反映されます。")
                }
                Section("地図の見た目") {
                    Picker("地図の見た目", selection: map.$preset) {
                        ForEach(MapAppearance.Preset.allCases, id: \.self) { Text($0.label) }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                }
                Section {
                    Link("お問い合わせ", destination: URL(string: "https://democounter.jp")!)
                    Button("データを削除する", role: .destructive) { confirmingDelete = true }
                }
            }
            .navigationTitle("設定")
            .dismissesKeyboardOnScroll()
            .task {
                guard let profile = await model.profile() else { return }
                name = profile.displayName ?? ""
                hideCount = profile.hideDemoCount
                loaded = true
            }
            .confirmationDialog("参加履歴と投稿が削除され、元に戻せません。人数の記録は匿名で残ります。", isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button("データを削除する", role: .destructive) { Task { await model.deleteAccount() } }
            }
        }
    }
}
