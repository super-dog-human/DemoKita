import DemoKitaKit
import SwiftUI
import UIKit

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.scenePhase) private var scenePhase
    @State private var name = ""
    /// 保存済みの名前。入力と違えば、画面を離れるときに保存する
    @State private var savedName = ""
    /// 読み込みが終わるまでは、切り替えを保存しない
    @State private var loaded = false
    @State private var confirmingDelete = false
    /// 押しても画面の他の場所は変わらないので、戻せたことをボタンに出す
    @State private var unblocked = false
    /// 1 件もブロックしていなければ、元に戻すボタンは出さない
    @AppStorage("hasBlocks") private var hasBlocks = false
    /// 確認の吹き出しが出ている間などに、システムが色を灰色にしているか
    @State private var dimmed = false
    private var map = MapSettings()

    /// 覚えている名前は、入力欄を作る時点で入れる（表示した後に入れると、欄が空のままになることがある）
    init(cachedName: String?) {
        _name = State(initialValue: cachedName ?? "")
        _savedName = State(initialValue: cachedName ?? "")
    }

    var body: some View {
        Stack {
            List {
                Section(tr("名前")) {
                    TextField(tr("市民"), text: $name)
                        // サーバーの上限（30 文字）を超えると保存できないので、入力で止める
                        .onValueChange(of: name) { new in
                            if new.count > 30 { name = String(new.prefix(30)) }
                        }
                        .accessibilityLabel(tr("名前"))
                }
                // 「表示」は、地図のボタンの状態にも使っているので、見出しは別のキーにする
                Section(tr("表示（見出し）")) {
                    // 値を 1 つ選ぶ項目は、左に名前、右に今の値を置き、押して出すメニューで選ぶ
                    row(tr("マップのテーマ")) {
                        Picker(tr("マップのテーマ"), selection: map.$preset) {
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
                    // 地図や言語の値は、システムが灰色にする。この 2 つは自動では変わらないので、同じ合図で色を変える
                    Link(destination: URL(string: "https://demokita.jp/contact.html")!) {
                        Text(tr("お問い合わせ")).foregroundColor(dimmed ? Color(UIColor.tertiaryLabel) : .accentColor)
                    }
                    // 戻した直後は、戻せたことが分かるように残し、画面を開き直すと消える
                    if hasBlocks || unblocked {
                        Button {
                            Task { unblocked = await model.unblockAll() }
                        } label: {
                            Text(unblocked ? tr("元に戻しました") : tr("非表示にした投稿者を元に戻す"))
                                .foregroundColor(dimmed || unblocked ? Color(UIColor.tertiaryLabel) : .accentColor)
                        }
                        .disabled(unblocked)
                    }
                }
                // 元に戻せないので、見出しを付けずに、他の項目から離して置く
                Section {
                    Button(tr("データを削除する"), role: .destructive) { confirmingDelete = true }
                } footer: {
                    // 問い合わせのときに確かめるためのもの。項目にはせず、一番下に薄く小さく出す
                    Text("\(tr("バージョン")) \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")")
                        .font(.caption2)
                        .foregroundColor(Color(UIColor.tertiaryLabel))
                        .frame(maxWidth: .infinity)
                        .padding(.top, 24)
                }
            }
            .themedList()
            .navigationBarHidden(true)
            .background(DimmingReader(dimmed: $dimmed))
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

/// システムが色を灰色にしたり戻したりする瞬間を受け取る
private struct DimmingReader: UIViewRepresentable {
    @Binding var dimmed: Bool

    final class Probe: UIView {
        var onChange: (Bool) -> Void = { _ in }

        override func tintColorDidChange() {
            super.tintColorDidChange()
            onChange(tintAdjustmentMode == .dimmed)
        }
    }

    func makeUIView(context: Context) -> Probe { Probe() }

    func updateUIView(_ view: Probe, context: Context) {
        view.onChange = { value in
            dimmed = value
        }
    }
}
