import DemoLogKit
import SwiftUI

struct SettingsView: View {
    var body: some View {
        Stack {
            List {
                row(tr("プライバシー"), "checkmark.shield") { PrivacySettings() }
                row(tr("アプリについて"), "info.circle") { AboutSettings() }
            }
            .listStyle(.plain)
            .themedList()
            .padding(.top, 16)
            .background(Theme.background)
            .navigationBarHidden(true)
        }
    }

    private func row<Destination: View>(_ title: String, _ symbol: String, @ViewBuilder destination: @escaping () -> Destination) -> some View {
        NavigationLink(destination: destination) {
            Label(title, systemImage: symbol)
                .font(.headline)
                .foregroundColor(Theme.ink)
                .frame(minHeight: 52)
        }
        .listRowBackground(Theme.background)
        .listRowSeparatorTint(Theme.line)
    }
}

/// 名前、非表示にした投稿者、データの削除
private struct PrivacySettings: View {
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

    var body: some View {
        List {
            Section(tr("名前")) {
                TextField(tr("主権者"), text: $name)
                    .accessibilityLabel(tr("名前"))
            }
            // 戻した直後は、戻せたことが分かるように残し、画面を開き直すと消える
            if hasBlocks || unblocked {
                Section {
                    Button(unblocked ? tr("元に戻しました") : tr("非表示にした投稿者を元に戻す")) {
                        Task { unblocked = await model.unblockAll() }
                    }
                    .disabled(unblocked)
                }
            }
            // 元に戻せないので、他の項目から離して置く
            Section {
                Button(tr("データを削除する"), role: .destructive) { confirmingDelete = true }
            }
        }
        .themedList()
        .navigationTitle(tr("プライバシー"))
        .navigationBarTitleDisplayMode(.inline)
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

/// 言語、お問い合わせ、版
private struct AboutSettings: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        List {
            Section {
                Picker(tr("言語"), selection: Binding(get: { model.language }, set: { model.setLanguage($0) })) {
                    Text(tr("端末の設定に合わせる")).tag(String?.none)
                    ForEach(AppLanguage.choices, id: \.code) { Text($0.name).tag(String?.some($0.code)) }
                }
                .pickerStyle(.menu)
                Link(tr("お問い合わせ"), destination: URL(string: "https://demolog.jp")!)
            } footer: {
                // 問い合わせのときに確かめるためのもの。項目にはせず、下に薄く小さく出す
                Text("\(tr("バージョン")) \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")")
                    .font(.caption2)
                    .foregroundColor(Theme.muted)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 24)
            }
        }
        .themedList()
        .navigationTitle(tr("アプリについて"))
        .navigationBarTitleDisplayMode(.inline)
    }
}
