import DemoCounterKit
import SwiftUI

struct TimelineTab: View {
    @EnvironmentObject private var model: AppModel
    @State private var opened: Message?

    var body: some View {
        Stack {
            list
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text(model.current?.title ?? "")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
        }
    }

    private var list: some View {
        List {
            if model.timeline.isEmpty { Text("まだありません").foregroundStyle(.secondary) }
            ForEach(model.timeline) { entry in
                switch entry.content {
                case .message(let message): row(message)
                case .join(let name): joinRow(name, at: entry.time)
                }
            }
            if let next = model.timelineNext {
                // 末尾が見えたら続きを読む。読むたびに作り直して、続けて見えている場合も次を読む
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .id(next)
                    .task { await model.loadOlderTimeline() }
            }
        }
        .listStyle(.plain)
        .refreshable { await reload(reset: true) }
        .task { await reload() }
        .sheet(item: $opened) { MessageDetail(message: $0).sheetContent() }
    }

    private func reload(reset: Bool = false) async {
        await model.sendPing()
        await model.loadMessages()
        await model.updateTimeline(reset: reset)
    }

    private func joinRow(_ name: String, at time: Date) -> some View {
        HStack(alignment: .top) {
            Image(systemName: "person.fill.checkmark").foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 4) {
                Text("\(name)さんがデモに参加しました").foregroundStyle(.secondary)
                Text(time, style: .time).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func row(_ message: Message) -> some View {
        Button { opened = message } label: {
            HStack(alignment: .top) {
                Image(systemName: message.category.symbol)
                    .foregroundStyle(message.category.color)
                    .accessibilityLabel(message.category.label)
                VStack(alignment: .leading, spacing: 4) {
                    Text(message.text).foregroundStyle(.primary)
                    HStack {
                        Text(message.author)
                        Text(message.postedAt, style: .time)
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }
            // 余白を押しても開くように、行の幅いっぱいを当たり判定にする
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
