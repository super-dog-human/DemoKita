import DemoCounterKit
import SwiftUI

extension MessageCategory {
    var color: Color { self == .urgent ? .red : .blue }
}

struct MessageDetail: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let message: Message
    @State private var reporting = false
    @State private var reported = false
    @State private var deleting = false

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
                    Text("\(message.author)\(message.mine ? "・自分" : "")・\(message.postedAt.formatted(date: .omitted, time: .shortened))")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    // 通報や削除はめったに使わないので、小さな印だけにする
                    if message.mine { deleteButton } else { reportButton }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
            }
            .navigationTitle("メッセージ")
            .navigationBarTitleDisplayMode(.inline)
            // いちばん押しやすい下の端は、いいねに使う
            .safeAreaInset(edge: .bottom) {
                LikeButton(message: message, large: true)
                    .padding(.horizontal)
                    .padding(.bottom, 8)
            }
        }
        .halfSheet()
    }

    private var reportButton: some View {
        Button { reporting = true } label: { smallIcon(reported ? "flag.fill" : "flag") }
            .buttonStyle(.plain)
            .disabled(reported)
            .accessibilityLabel(reported ? "連絡しました" : "管理者に連絡")
            .confirmationDialog("管理者に連絡する理由", isPresented: $reporting, titleVisibility: .visible) {
                ForEach(ReportReason.allCases, id: \.self) { reason in
                    Button(reason.label) {
                        Task {
                            await model.report(message, reason: reason)
                            reported = model.errorMessage == nil
                        }
                    }
                }
            }
    }

    /// 1 回押しただけでは消さない
    private var deleteButton: some View {
        Button { deleting = true } label: { smallIcon("trash") }
            .buttonStyle(.plain)
            .accessibilityLabel("削除")
            .confirmationDialog("このメッセージを削除しますか？", isPresented: $deleting, titleVisibility: .visible) {
                Button("削除する", role: .destructive) {
                    Task {
                        await model.delete(message)
                        dismiss()
                    }
                }
            }
    }

    private func smallIcon(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .frame(width: 44, height: 44, alignment: .leading)
            .contentShape(Rectangle())
    }
}
