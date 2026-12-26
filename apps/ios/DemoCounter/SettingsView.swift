import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.scenePhase) private var scenePhase
    @State private var name = ""
    /// 保存済みの表示名。入力と違えば、画面を離れるときに保存する
    @State private var savedName = ""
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
                }
                Section {
                    Toggle("参加回数を隠す", isOn: Binding(get: { hideCount }, set: { hidden in
                        hideCount = hidden
                        Task { if !(await model.setHideDemoCount(hidden)) { hideCount = !hidden } }
                    }))
                    .disabled(!loaded)
                } footer: {
                    Text("名前の後ろに表示される、参加したデモの数を隠します。")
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
            .navigationBarHidden(true)
            .dismissesKeyboardOnScroll()
            .task {
                guard let profile = await model.profile() else { return }
                // 保存に失敗して残っている入力は、上書きしない
                if name == savedName {
                    name = profile.displayName ?? ""
                    savedName = name
                }
                hideCount = profile.hideDemoCount
                loaded = true
            }
            .confirmationDialog("参加履歴と投稿が削除され、元に戻せません。人数の記録は匿名で残ります。", isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button("データを削除する", role: .destructive) {
                    // 削除した後に、入力中の名前を保存しない
                    name = ""
                    savedName = ""
                    Task { await model.deleteAccount() }
                }
            }
            .onDisappear(perform: saveName)
            .onValueChange(of: scenePhase) { phase in
                if phase != .active { saveName() }
            }
        }
    }

    private func saveName() {
        guard loaded, name != savedName else { return }
        let previous = savedName
        let next = name
        savedName = next
        Task {
            if !(await model.setDisplayName(next)) { savedName = previous }
        }
    }
}
