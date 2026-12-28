import DemoLogKit
import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.scenePhase) private var scenePhase
    @State private var name = ""
    /// 保存済みの表示名。入力と違えば、画面を離れるときに保存する
    @State private var savedName = ""
    /// 読み込みが終わるまでは、切り替えを保存しない
    @State private var loaded = false
    @State private var confirmingDelete = false
    /// 押しても画面の他の場所は変わらないので、戻せたことをボタンに出す
    @State private var unblocked = false
    private var map = MapSettings()

    var body: some View {
        Stack {
            List {
                Section(tr("表示名")) {
                    TextField(tr("主権者"), text: $name)
                        .accessibilityLabel(tr("表示名"))
                }
                // 「表示」は、地図のボタンの状態にも使っているので、見出しは別のキーにする
                Section(tr("表示（見出し）")) {
                    // 値を 1 つ選ぶ項目は、左に名前、右に今の値を置き、押して出すメニューで選ぶ
                    row(tr("地図")) {
                        Picker(tr("地図"), selection: map.$preset) {
                            ForEach(MapAppearance.Preset.allCases, id: \.self) { Text($0.label) }
                        }
                    }
                    row(tr("言語")) {
                        Picker(tr("言語"), selection: Binding(get: { model.language }, set: { model.setLanguage($0) })) {
                            Text(tr("端末の設定に合わせる")).tag(String?.none)
                            ForEach(AppLanguage.choices, id: \.code) { Text($0.name).tag(String?.some($0.code)) }
                        }
                    }
                }
                Section(tr("その他")) {
                    Link(tr("お問い合わせ"), destination: URL(string: "https://demolog.jp")!)
                        // 確認を出している間は、地図や言語の値と同じように灰色にする（値の方は iOS が自動で灰色にする）
                        .disabled(confirmingDelete)
                    Button(unblocked ? tr("元に戻しました") : tr("非表示にした投稿者を元に戻す")) {
                        Task { unblocked = await model.unblockAll() }
                    }
                    .disabled(unblocked || confirmingDelete)
                }
                // 元に戻せないので、見出しを付けずに、他の項目から離して置く
                Section {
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
                loaded = true
            }
            .confirmationDialog(tr("参加履歴と投稿が削除されます。人数の記録は匿名で残ります。"), isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button(tr("削除を実行する"), role: .destructive) {
                    // 削除した後に、入力中の名前を保存しない
                    name = ""
                    savedName = ""
                    Task { await model.deleteAccount() }
                }
            }
            .onAppear { unblocked = false }
            .onDisappear(perform: saveName)
            .onValueChange(of: scenePhase) { phase in
                if phase != .active { saveName() }
            }
        }
    }

    private func row(_ title: String, @ViewBuilder picker: () -> some View) -> some View {
        HStack {
            Text(title)
            Spacer()
            picker()
                .pickerStyle(.menu)
                .labelsHidden()
                .fixedSize()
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
