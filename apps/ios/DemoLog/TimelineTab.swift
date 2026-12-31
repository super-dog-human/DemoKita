import DemoLogKit
import SwiftUI

struct TimelineTab: View {
    @EnvironmentObject private var model: AppModel
    @State private var opened: Message?

    var body: some View {
        VStack(spacing: 0) {
            header
            list
        }
        .background(Theme.background)
    }

    private var header: some View {
        HStack(spacing: 8) {
            Circle().fill(Theme.green).frame(width: 8, height: 8).accessibilityHidden(true)
            Text(model.current?.title ?? "")
                .font(.headline)
                .foregroundColor(Theme.ink)
                .lineLimit(1)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            joinFilter
        }
        // 地図の見出しと、高さと左右の位置を合わせる
        .padding(.leading, 28)
        .padding(.trailing, 16)
        .frame(height: 44)
        .padding(.top, 4)
        .overlay(alignment: .bottom) { Rule().padding(.horizontal, 20) }
    }

    /// 吹き出し（メッセージ）だけにするか、参加のお知らせも出すかを切り替える
    private var joinFilter: some View {
        let only = model.timelineOnly == .messages
        return Button {
            Task { await model.filterTimeline(only ? nil : .messages) }
        } label: {
            Image(systemName: only ? "bubble.left.fill" : "bubble.left")
                .foregroundColor(only ? Theme.green : Theme.muted)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(tr("メッセージのみ"))
        .accessibilityAddTraits(only ? .isSelected : [])
    }

    private var list: some View {
        List {
            Group {
                if model.timeline.isEmpty {
                    if model.timelineFetched == nil {
                        ProgressView().frame(maxWidth: .infinity)
                    } else {
                        Text(tr("まだありません")).foregroundColor(Theme.muted)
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
            .listRowInsets(EdgeInsets(top: 12, leading: 20, bottom: 12, trailing: 20))
            .listRowBackground(Theme.background)
            .listRowSeparator(.hidden, edges: .top)
            .listRowSeparatorTint(Theme.line)
            .fullWidthSeparator()
        }
        .listStyle(.plain)
        .themedList()
        .refreshable { await model.updateTimeline(reset: true) }
        .resetsRefreshOnReturn()
        .task { await model.updateTimeline() }
        .onAppear { model.timelineVisible = true }
        .onDisappear { model.timelineVisible = false }
        .sheet(item: $opened) { MessageDetail(message: $0).sheetContent() }
    }

    private func joinRow(_ name: String, at time: Date) -> some View {
        HStack(spacing: 14) {
            Image(systemName: "person.fill").foregroundColor(Theme.green).frame(width: 34).accessibilityHidden(true)
            Text(tr("%@さんが参加しました", name)).foregroundColor(Theme.muted)
            Spacer(minLength: 8)
            Text(time, style: .time).font(.caption).monospacedDigit().foregroundColor(Theme.muted)
        }
        .frame(minHeight: 40)
        .accessibilityElement(children: .combine)
    }
}

/// 一覧の 1 件のメッセージ
struct MessageRow: View {
    @EnvironmentObject private var model: AppModel
    let message: Message
    let open: () -> Void

    var body: some View {
        // 開く場所といいねを別々のボタンにする
        ZStack(alignment: .bottomTrailing) {
            Button(action: open) {
                HStack(alignment: .top, spacing: 14) {
                    Image(systemName: message.category.symbol)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(width: 34, height: 34)
                        .background(Circle().fill(message.category.color))
                        .accessibilityLabel(message.category.label)
                    VStack(alignment: .leading, spacing: 8) {
                        // 改行の多い投稿で一覧が埋まらないように、全文は詳細で読む
                        Text(message.text).foregroundColor(Theme.ink).lineLimit(5)
                        Text(message.author).font(.caption.bold()).foregroundColor(Theme.muted)
                            // いいねと重ならないようにする
                            .padding(.trailing, 100)
                    }
                    Spacer(minLength: 8)
                    Text(message.postedAt, style: .time).font(.caption).monospacedDigit().foregroundColor(Theme.muted)
                }
                // 余白を押しても開くように、行の幅いっぱいを当たり判定にする
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            HStack(spacing: 0) {
                // 地図にピンがある間は、その場所へ移れる
                TimelineView(.periodic(from: .now, by: 60)) { _ in
                    if message.isOnMap {
                        Button { model.showOnMap(message) } label: {
                            Image(systemName: "mappin.and.ellipse")
                                .font(.subheadline)
                                .foregroundColor(Theme.green)
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(tr("マップで見る"))
                    }
                }
                .fixedSize()
                LikeButton(message: message)
            }
            .padding(.bottom, -12)
            .padding(.trailing, -8)
        }
    }
}
