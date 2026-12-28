import DemoLogKit
import SwiftUI

/// 参加履歴を見るだけの画面。参加は地図のピンから行う
struct RecordTab: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Stack {
            List(model.history) { item in
                HStack(spacing: 12) {
                    CommendationBadge()
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.title)
                        Text(item.joinedAt, format: .dateTime.year().month().day().hour().minute())
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(item.total.map { tr("参加人数：%@人", $0.formatted()) } ?? tr("参加人数：集計中"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .accessibilityElement(children: .combine)
            }
            .overlay {
                if model.history.isEmpty {
                    EmptyNotice(title: tr("参加履歴はまだありません"), symbol: "checkmark.circle", text: tr("地図のデモのピンから参加できます"))
                }
            }
            .topSpaceOnOldSystems()
            // 何の画面かは見れば分かるので、大きな見出しは出さない
            .navigationBarHidden(true)
            .refreshable { await model.refresh() }
            .resetsRefreshOnReturn()
        }
    }
}

/// 参加をたたえる印。月桂樹とメガホン。月桂樹がない iOS 15 では、表彰のリボンにする
private struct CommendationBadge: View {
    var body: some View {
        Group {
            if #available(iOS 16, *) {
                HStack(spacing: 0) {
                    Image(systemName: "laurel.leading")
                    Image(systemName: "megaphone.fill").font(.footnote)
                    Image(systemName: "laurel.trailing")
                }
                .font(.title)
                .frame(width: 56)
            } else {
                // リボンは細いので、月桂樹と同じ幅を取ると左右が空きすぎる
                Image(systemName: "rosette").font(.title).frame(width: 28)
            }
        }
        .foregroundStyle(Color(red: 0.85, green: 0.65, blue: 0.13))
        .accessibilityHidden(true)
    }
}
