import DemoLogKit
import SwiftUI

/// ハートと件数。誰が押したかは出さない。参加していなければ件数を見るだけ
struct LikeButton: View {
    @EnvironmentObject private var model: AppModel
    let message: Message
    /// 詳細の画面では、少し大きくする
    var prominent = false

    var body: some View {
        let current = model.latest(message)
        Button { Task { await model.toggleLike(current) } } label: {
            HStack(spacing: 4) {
                Image(systemName: current.liked ? "heart.fill" : "heart")
                if current.likes > 0 { Text(current.likes >= 100 ? "100+" : current.likes.formatted()).monospacedDigit() }
            }
            .font(prominent ? .title3 : .subheadline)
            .foregroundStyle(current.liked ? Color.pink : .secondary)
            // 小さな印でも押しやすいように、当たり判定を広げる
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .disabled(!model.canLike(current))
        .accessibilityLabel(tr("いいね"))
        .accessibilityValue(tr(current.liked ? "%@件・押しています" : "%@件", "\(current.likes)"))
    }
}
