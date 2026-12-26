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
                ToolbarItemGroup(placement: .navigationBarTrailing) {
                    filterButton("参加のお知らせ", symbol: "person", kind: .joins, other: .messages)
                    filterButton("メッセージ", symbol: "bubble.left", kind: .messages, other: .joins)
                }
            }
        }
    }

    /// 参加のお知らせとメッセージの表示を切り替える。両方は消せないので、残りを消すと入れ替わる
    private func filterButton(_ label: String, symbol: String, kind: TimelineKind, other: TimelineKind) -> some View {
        let shown = model.timelineOnly != other
        return Button {
            // 両方出ていれば消し、消えていれば両方に戻す。これだけを出しているときは、もう片方に移る
            let only: TimelineKind? = !shown ? nil : other
            Task { await model.filterTimeline(only) }
        } label: {
            Image(systemName: shown ? "\(symbol).fill" : symbol)
                .font(.footnote)
                .foregroundStyle(shown ? Color.accentColor : .gray)
        }
        .accessibilityLabel(label)
        .accessibilityValue(shown ? "表示" : "非表示")
    }

    private var list: some View {
        List {
            if model.timeline.isEmpty {
                if model.timelineFetched == nil {
                    ProgressView().frame(maxWidth: .infinity)
                } else {
                    Text("まだありません").foregroundStyle(.secondary)
                }
            }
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
        .refreshable { await model.updateTimeline(reset: true) }
        .task { await model.updateTimeline() }
        .onAppear { model.timelineVisible = true }
        .onDisappear { model.timelineVisible = false }
        .sheet(item: $opened) { MessageDetail(message: $0).sheetContent() }
    }

    private func joinRow(_ name: String, at time: Date) -> some View {
        HStack(alignment: .top) {
            Image(systemName: "person.fill").foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 4) {
                Text("\(name)さんがデモに参加しました").foregroundStyle(.secondary)
                Text(time, style: .time).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func row(_ message: Message) -> some View {
        // 開く場所といいねを別々のボタンにする
        HStack {
            Button { opened = message } label: {
                HStack(alignment: .top) {
                    Image(systemName: "circle.fill")
                        .font(.caption)
                        .foregroundStyle(message.category.color)
                        .accessibilityLabel(message.category.label)
                    VStack(alignment: .leading, spacing: 4) {
                        // 改行の多い投稿で一覧が埋まらないように、全文は詳細で読む
                        Text(message.text).foregroundStyle(.primary).lineLimit(5)
                        // 名前が長くても時刻が離れないよう、ひと続きの文にして折り返す
                        (Text("\(message.author)　") + Text(message.postedAt, style: .time))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                }
                // 余白を押しても開くように、行の幅いっぱいを当たり判定にする
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            LikeButton(message: message)
        }
    }
}
