import DemoCounterKit
import SwiftUI

struct TimelineTab: View {
    @Environment(AppModel.self) private var model
    @State private var opened: Message?

    var body: some View {
        NavigationStack {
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

    /// メッセージと参加を、新しい順に 1 本に並べる
    private var entries: [Entry] {
        let messages = model.currentMessages.map { Entry(id: $0.id, time: $0.postedAt, content: .message($0)) }
        let joins = (model.snapshot?.participants ?? []).enumerated().map { index, p in
            Entry(id: "join-\(index)", time: p.joinedAt, content: .join(p.name))
        }
        return (messages + joins).sorted { $0.time > $1.time }
    }

    private var list: some View {
        List {
            Section {
                if entries.isEmpty { Text("まだありません").foregroundStyle(.secondary) }
                ForEach(entries) { entry in
                    switch entry.content {
                    case .message(let message): row(message)
                    case .join(let name): joinRow(name, at: entry.time)
                    }
                }
            } footer: {
                Text("投稿は、地図で自分の位置を押してください。参加のお知らせは、5分ごとに更新されます。")
            }
        }
        .listStyle(.plain)
        .refreshable { await reload() }
        .task { await reload() }
        .sheet(item: $opened) { MessageDetail(message: $0).sheetContent() }
    }

    private func reload() async {
        await model.sendPing()
        await model.loadMessages()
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

private struct Entry: Identifiable {
    enum Content {
        case message(Message)
        case join(String)
    }

    let id: String
    let time: Date
    let content: Content
}
