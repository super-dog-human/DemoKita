import SwiftUI

/// 参加履歴を見るだけの画面。参加は地図のピンから行う
struct RecordTab: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        NavigationStack {
            List(model.history) { item in
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.title)
                    Text(item.joinedAt, format: .dateTime.year().month().day().hour().minute())
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .overlay {
                if model.history.isEmpty {
                    ContentUnavailableView("参加記録はまだありません", systemImage: "checkmark.circle",
                                           description: Text("地図のデモのピンから参加できます"))
                }
            }
            .navigationTitle("参加記録")
            .refreshable { await model.refresh() }
        }
    }
}
