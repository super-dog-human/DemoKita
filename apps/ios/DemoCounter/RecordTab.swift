import SwiftUI

/// 参加履歴を見るだけの画面。参加は地図のピンから行う
struct RecordTab: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Stack {
            List(model.history) { item in
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.title)
                    Text(item.joinedAt, format: .dateTime.year().month().day().hour().minute())
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(item.total.map { "参加人数：\($0.formatted())人" } ?? "参加人数：開催の翌日に確定")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .overlay {
                if model.history.isEmpty {
                    EmptyNotice(title: "参加記録はまだありません", symbol: "checkmark.circle", text: "地図のデモのピンから参加できます")
                }
            }
            .navigationTitle("参加記録")
            .refreshable { await model.refresh() }
        }
    }
}
