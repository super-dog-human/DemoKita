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
                        Text(item.total.map { "総参加人数：\($0.formatted())人" } ?? "総参加人数：集計中")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .overlay {
                if model.history.isEmpty {
                    EmptyNotice(title: "参加履歴はまだありません", symbol: "checkmark.circle", text: "地図のデモのピンから参加できます")
                }
            }
            // 何の画面かは見れば分かるので、大きな見出しは出さない
            .navigationBarHidden(true)
            .refreshable { await model.refresh() }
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
            } else {
                Image(systemName: "rosette").font(.title)
            }
        }
        .foregroundStyle(Color(red: 0.85, green: 0.65, blue: 0.13))
        .frame(width: 56)
        .accessibilityHidden(true)
    }
}
