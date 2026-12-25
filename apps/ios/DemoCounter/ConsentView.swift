import SwiftUI

struct ConsentView: View {
    let agree: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("はじめる前に").font(.largeTitle.bold())
                Text("このアプリは、デモの開始地点の近くにいたことを記録し、参加人数を数えます。")
                section("記録するもの", "参加したデモと時刻（5分刻み）、約50mのマスに丸めた位置。正確な位置は保存しません。")
                section("ほかの参加者に見えるもの", "表示名（初期値は「主権者」）と参加時刻、地図上の人数の分布。1人だけの場所も表示されるため、居場所が分かることがあります。")
                section("アプリを使う人の誰もが見られるもの", "投稿したメッセージ、表示名、参加デモ数（設定で隠せます）、投稿した場所（約50m）。参加していない人も、開催日のうちは読めます。")
                section("機種変更", "引き継ぎ用の情報を iCloud キーチェーンに保存します。同じ Apple アカウントの端末で、参加の記録を引き継げます。")
                section("地図の提供元", "地図の表示には Google Maps を使います。端末の識別子や利用状況などが Google に送られます。")
                section("公開されるもの", "デモ終了後の人数と、開始地点の周辺の分布。")
                section("注意", "デモへの参加は、思想や信条に関わる情報です。納得した場合だけ使ってください。投稿では、個人情報の書き込みや嫌がらせを禁止します。違反した投稿は、管理者に連絡できます。")
                Button("同意してはじめる", action: agree)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .frame(maxWidth: .infinity)
                    .accessibilityIdentifier("agree")
            }
            .padding()
        }
    }

    private func section(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.headline)
            Text(text).foregroundStyle(.secondary)
        }
    }
}
