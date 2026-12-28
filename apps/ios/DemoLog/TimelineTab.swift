import DemoLogKit
import SwiftUI

struct TimelineTab: View {
    @EnvironmentObject private var model: AppModel
    @State private var opened: Message?

    var body: some View {
        Stack {
            content
                .navigationBarTitleDisplayMode(.inline)
        }
    }

    /// iOS 26 からは、ツールバーのボタンにガラスの台が付く。小さな印には大げさなので外す
    @ViewBuilder private var content: some View {
        if #available(iOS 26, *) {
            list.toolbar {
                title
                ToolbarItem(placement: .navigationBarTrailing) { joinFilter }
                    .sharedBackgroundVisibility(.hidden)
            }
        } else {
            list.toolbar {
                title
                ToolbarItem(placement: .navigationBarTrailing) { joinFilter }
            }
        }
    }

    private var title: ToolbarItem<Void, some View> {
        ToolbarItem(placement: .principal) {
            Text(model.current?.title ?? "")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
        }
    }

    /// 参加のお知らせの表示を切り替える。メッセージは常に出す
    private var joinFilter: some View {
        let shown = model.timelineOnly != .messages
        return Button {
            Task { await model.filterTimeline(shown ? .messages : nil) }
        } label: {
            Image(systemName: shown ? "person.fill" : "person")
                .font(.footnote)
                .foregroundStyle(shown ? Color.accentColor : .gray)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(tr("参加のお知らせ"))
        .accessibilityValue(shown ? tr("表示") : tr("非表示"))
    }

    private var list: some View {
        List {
            if model.timeline.isEmpty {
                if model.timelineFetched == nil {
                    ProgressView().frame(maxWidth: .infinity)
                } else {
                    Text(tr("まだありません")).foregroundStyle(.secondary)
                }
            }
            ForEach(model.timeline) { entry in
                switch entry.content {
                case .message(let message): MessageRow(message: message) { opened = message }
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
        .resetsRefreshOnReturn()
        .task { await model.updateTimeline() }
        .onAppear { model.timelineVisible = true }
        .onDisappear { model.timelineVisible = false }
        .sheet(item: $opened) { MessageDetail(message: $0).sheetContent() }
    }

    private func joinRow(_ name: String, at time: Date) -> some View {
        HStack(alignment: .top) {
            Image(systemName: "person.fill").foregroundStyle(.secondary).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(tr("%@さんがデモに参加しました", name)).foregroundStyle(.secondary)
                Text(time, style: .time).font(.caption).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// 一覧の 1 件のメッセージ
struct MessageRow: View {
    let message: Message
    let open: () -> Void

    var body: some View {
        // 開く場所といいねを別々のボタンにする
        HStack {
            Button(action: open) {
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
