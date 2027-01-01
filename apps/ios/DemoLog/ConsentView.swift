import DemoLogKit
import SwiftUI

struct ConsentView: View {
    /// 入力した名前を渡す。空欄なら空文字
    let agree: (String) -> Void
    @State private var name = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(tr("はじめる前に")).font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                Text(tr("このアプリは、デモの開始地点の近くにいたことを記録し、参加人数を数えます。"))
                VStack(alignment: .leading, spacing: 4) {
                    Text(tr("名前")).font(.headline)
                    TextField(tr("主権者"), text: $name)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityLabel(tr("名前"))
                        .accessibilityIdentifier("name")
                    Text(tr("本名でなくてかまいません。後から設定で変えられます。")).font(.footnote).foregroundStyle(.secondary)
                }
                section(tr("誰でも見られるもの（参加していない人にも）"), tr("・地図上の人数の分布。あなたの位置は約50m単位で数えます。開催中は2人以上いる場所だけを表示し、地図を引くと約200mの範囲でもまとめます。翌日以降のWeb版では、1人だけの場所も表示します。"))
                section(tr("同じデモの参加者が見られるもの"), tr("・名前と、参加した時刻（5分刻み）。\n・投稿したメッセージと、その名前、投稿した場所（丸めない、そのままの位置）。"))
                section(tr("デモの後に公開されるもの"), tr("参加人数と、開始地点の周辺の分布の移り変わり。"))
                section(tr("位置を送るとき"), tr("参加中で、アプリを開いていて、会場の中にいる間だけ地図に載ります。この分布のための位置は、約50mに丸めて保存します。"))
                section(tr("記録するもの"), tr("参加したデモと時刻（5分刻み）、約50mのマスに丸めた位置。投稿した場所だけは、そのまま保存し、開催日の翌日以降に消します。データを削除しても、人数の記録は匿名で残ります。"))
                section(tr("機種変更"), tr("引き継ぎ用の情報を iCloud キーチェーンに保存します。同じ Apple アカウントの端末で、参加の記録を引き継げます。"))
                section(tr("地図の提供元"), tr("地図の表示には Google Maps を使います。端末の識別子や利用状況などが Google に送られます。"))
                section(tr("注意"), tr("デモへの参加は、思想や信条に関わる情報です。納得した場合だけ使ってください。投稿では、個人情報の書き込みや嫌がらせを禁止します。違反した投稿は、管理者に連絡できます。"))
                Button { agree(name.trimmingCharacters(in: .whitespacesAndNewlines)) } label: {
                    Text(tr("同意してはじめる")).foregroundColor(Theme.onGreen)
                }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .frame(maxWidth: .infinity)
                    .accessibilityIdentifier("agree")
            }
            .padding()
        }
        .dismissesKeyboardOnScroll()
        .onValueChange(of: name) { new in
            if new.count > 30 { name = String(new.prefix(30)) }
        }
    }

    private func section(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            Text(text).foregroundStyle(.secondary)
        }
    }
}
