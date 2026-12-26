import DemoCounterKit
import SwiftUI

/// ハートと件数。誰が押したかは出さない。参加していなければ件数を見るだけ
struct LikeButton: View {
    @EnvironmentObject private var model: AppModel
    let message: Message
    /// 詳細の画面では、横幅いっぱいの押しやすいボタンにする
    var large = false

    var body: some View {
        let current = model.latest(message)
        let button = Button { Task { await model.toggleLike(current) } } label: {
            HStack(spacing: large ? 8 : 4) {
                Image(systemName: current.liked ? "heart.fill" : "heart")
                if large { Text("いいね") }
                if current.likes > 0 { Text(current.likes.formatted()).monospacedDigit() }
            }
            .font(large ? .headline : .subheadline)
            .foregroundStyle(current.liked ? Color.pink : large ? .primary : .secondary)
            // 小さな印でも押しやすいように、当たり判定を広げる
            .frame(minWidth: 44, maxWidth: large ? .infinity : nil, minHeight: 44)
            .contentShape(Rectangle())
        }
        Group {
            if large {
                button.buttonStyle(.bordered).controlSize(.large).tint(current.liked ? .pink : .gray)
            } else {
                button.buttonStyle(.borderless)
            }
        }
        .disabled(!model.canLike(current))
        .accessibilityLabel("いいね")
        .accessibilityValue("\(current.likes)件\(current.liked ? "・押しています" : "")")
    }
}
