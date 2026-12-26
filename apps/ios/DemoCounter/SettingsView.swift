import DemoCounterKit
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
                Section(tr("表示名")) {
                    TextField(tr("主権者"), text: $name)
                }
                Section {
                    Toggle(tr("参加回数を隠す"), isOn: Binding(get: { hideCount }, set: { hidden in
                        hideCount = hidden
                        Task { if !(await model.setHideDemoCount(hidden)) { hideCount = !hidden } }
                    }))
                    .disabled(!loaded)
                } footer: {
                    Text(tr("名前の後ろに表示される、参加したデモの数を隠します。"))
                }
                Section(tr("地図の見た目")) {
                    Picker(tr("地図の見た目"), selection: map.$preset) {
                        ForEach(MapAppearance.Preset.allCases, id: \.self) { Text($0.label) }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                }
                Section {
                    // 選択肢が増えても長くならないよう、押して出すメニューにする
                    HStack {
                        Text(tr("言語"))
                        Spacer()
                        Picker(tr("言語"), selection: Binding(get: { model.language }, set: { model.setLanguage($0) })) {
                            Text(tr("端末の設定に合わせる")).tag(String?.none)
                            ForEach(AppLanguage.choices, id: \.code) { Text($0.name).tag(String?.some($0.code)) }
                        }
                        .pickerStyle(.menu)
                        .labelsHidden()
                    }
                } footer: {
                    Text(tr("地図の地名など一部は、アプリを開き直すと切り替わります。"))
                }
                Section {
                    Link(tr("お問い合わせ"), destination: URL(string: "https://democounter.jp")!)
                    Button(tr("データを削除する"), role: .destructive) { confirmingDelete = true }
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
            .confirmationDialog(tr("参加履歴と投稿が削除され、元に戻せません。人数の記録は匿名で残ります。"), isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button(tr("データを削除する"), role: .destructive) {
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
