import DemoCounterKit
import SwiftUI

/// 今日のデモを近い順に並べる。地図のピンを探さなくても選べるようにする
struct DemoList: View {
    @EnvironmentObject private var model: AppModel
    let choose: (Demo) -> Void

    private var demos: [Demo] {
        guard let here = model.here else { return model.today.sorted { $0.startAt < $1.startAt } }
        return model.today.sorted { $0.distance(to: here) < $1.distance(to: here) }
    }

    var body: some View {
        Stack {
            List(demos) { demo in
                Button { choose(demo) } label: { row(demo) }
                    .buttonStyle(.plain)
            }
            .listStyle(.plain)
            .overlay {
                if demos.isEmpty { Text(tr("今日のデモはありません")).foregroundStyle(.secondary) }
            }
            .navigationTitle(tr("今日のデモ"))
            .navigationBarTitleDisplayMode(.inline)
        }
        .halfSheet()
    }

    private func row(_ demo: Demo) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(demo.title).lineLimit(2)
            Text([demo.period, model.here.map { Demo.length(demo.distance(to: $0)) }, model.isActive(demo) ? tr("参加中") : nil]
                .compactMap { $0 }.joined(separator: "・"))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
    }
}

/// デモのメッセージ。参加していなくても、開催日のうちは読める
struct DemoMessages: View {
    @EnvironmentObject private var model: AppModel
    let demo: Demo
    /// nil は読み込み中
    @State private var messages: [Message]?
    @State private var opened: Message?

    var body: some View {
        Stack {
            List {
                if let messages {
                    if messages.isEmpty { Text(tr("まだありません")).foregroundStyle(.secondary) }
                    ForEach(messages) { message in
                        MessageRow(message: model.latest(message)) { opened = message }
                    }
                } else {
                    ProgressView().frame(maxWidth: .infinity)
                }
            }
            .listStyle(.plain)
            .refreshable { await load() }
            .task { await load() }
            .navigationTitle(tr("メッセージ"))
            .navigationBarTitleDisplayMode(.inline)
            // 閉じた後は、削除などを反映する
            .sheet(item: $opened, onDismiss: { Task { await load() } }) { MessageDetail(message: $0).sheetContent() }
        }
    }

    private func load() async {
        messages = await model.messages(of: demo)
    }
}
