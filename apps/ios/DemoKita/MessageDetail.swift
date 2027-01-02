import DemoKitaKit
import SwiftUI

extension MessageCategory {
    var color: Color { self == .urgent ? Theme.redFill : Theme.greenFill }
    /// color で塗った上に載せる文字と絵の色
    var onColor: Color { self == .urgent ? .white : Theme.onGreen }
    var symbol: String { self == .urgent ? "exclamationmark" : "ellipsis" }
}

struct MessageDetail: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let message: Message
    /// 地図へ移る操作。地図から開いたときは渡さない
    var showOnMap: (() -> Void)? = nil
    @State private var reporting = false
    @State private var deleting = false
    @State private var blocking = false

    var body: some View {
        Stack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .firstTextBaseline) {
                        Image(systemName: "circle.fill")
                            .font(.caption)
                            .foregroundStyle(message.category.color)
                            .accessibilityLabel(message.category.label)
                        Text(message.text)
                    }
                    .font(.title3)
                    // 地図にピンがある間は、その場所へ移れる
                    if let showOnMap, message.isOnMap {
                        Button {
                            dismiss()
                            showOnMap()
                        } label: {
                            Label(tr("マップで見る"), systemImage: "mappin.and.ellipse")
                                .font(.subheadline.bold())
                                .foregroundColor(Theme.green)
                                .padding(.horizontal, 16)
                                .frame(minHeight: 44)
                                .overlay(Capsule().stroke(Theme.line))
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                    HStack {
                        Text([message.author, message.postedAt.formatted(.dateTime.hour().minute().locale(AppLanguage.locale))].joined(separator: "・"))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        Spacer()
                        LikeButton(message: message, prominent: true)
                    }
                    // 通報や削除はめったに使わないので、小さな印だけにする
                    if message.mine {
                        deleteButton
                    } else {
                        HStack(spacing: 4) {
                            blockButton
                            reportButton
                            if model.reportSent.contains(message.id) {
                                Text(tr("通報しました")).font(.footnote).foregroundStyle(.secondary)
                                    // 印の押せる範囲は広いので、その分を詰める
                                    .padding(.leading, -16)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
            }
            .navigationTitle(tr("メッセージ"))
            .navigationBarTitleDisplayMode(.inline)
        }
        .halfSheet()
    }

    // 通報した後は何もしない。無効にすると灰色になり、タップを受けないようにすると隣のボタンが反応する
    private var reportButton: some View {
        let reported = model.reported.contains(message.id)
        return Button { if !reported { reporting = true } } label: { smallIcon(reported ? "flag.fill" : "flag", color: reported ? Theme.green : .secondary) }
            .buttonStyle(.plain)
            .accessibilityLabel(reported ? tr("通報しました") : tr("管理者に連絡"))
            .confirmationDialog(tr("管理者に連絡する理由"), isPresented: $reporting, titleVisibility: .visible) {
                ForEach(ReportReason.allCases, id: \.self) { reason in
                    Button(reason.label) {
                        Task {
                            await model.report(message, reason: reason)
                        }
                    }
                }
            }
    }

    private var blockButton: some View {
        Button { blocking = true } label: { smallIcon("eye.slash") }
            .buttonStyle(.plain)
            .accessibilityLabel(tr("この投稿者を表示しない"))
            .confirmationDialog(tr("この投稿者のメッセージを表示しないようにしますか？"), isPresented: $blocking, titleVisibility: .visible) {
                Button(tr("この投稿者を表示しない"), role: .destructive) {
                    Task {
                        if await model.block(message) { dismiss() }
                    }
                }
            }
    }

    /// 1 回押しただけでは消さない
    private var deleteButton: some View {
        Button { deleting = true } label: { smallIcon("trash") }
            .buttonStyle(.plain)
            .accessibilityLabel(tr("削除"))
            .confirmationDialog(tr("このメッセージを削除しますか？"), isPresented: $deleting, titleVisibility: .visible) {
                Button(tr("削除する"), role: .destructive) {
                    Task {
                        await model.delete(message)
                        dismiss()
                    }
                }
            }
    }

    private func smallIcon(_ symbol: String, color: Color = .secondary) -> some View {
        Image(systemName: symbol)
            .font(.subheadline)
            .foregroundStyle(color)
            .frame(width: 36, height: 44, alignment: .leading)
            .contentShape(Rectangle())
    }
}
