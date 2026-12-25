import DemoCounterKit
import SwiftUI

extension MessageCategory {
    var color: Color { self == .urgent ? .red : .blue }
    var symbol: String { self == .urgent ? "exclamationmark.triangle.fill" : "info.circle.fill" }
}

extension Message {
    /// 名前の後ろの数字は、参加認証したことのあるデモの数
    var author: String { "\(displayName ?? "匿名")（\(authorDemoCount)）" }
}

struct MessageDetail: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let message: Message
    @State private var reporting = false
    @State private var reported = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Label(message.category.label, systemImage: message.category.symbol)
                        .foregroundStyle(message.category.color)
                    Text(message.body)
                }
                Section {
                    LabeledContent("投稿者", value: message.mine ? "\(message.author)・自分" : message.author)
                    LabeledContent("投稿時刻") { Text(message.postedAt, style: .time) }
                } footer: {
                    Text("名前の後ろの数字は、投稿者が参加認証したデモの数です。")
                }
                Section {
                    if message.mine {
                        Button("削除", role: .destructive) {
                            Task {
                                await model.delete(message)
                                dismiss()
                            }
                        }
                    } else {
                        Button(reported ? "通報しました" : "管理者に通報") { reporting = true }
                            .disabled(reported)
                        Button("この投稿者をブロック", role: .destructive) {
                            Task {
                                await model.block(message)
                                dismiss()
                            }
                        }
                    }
                }
            }
            .navigationTitle("メッセージ")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("閉じる") { dismiss() } }
            .confirmationDialog("通報の理由", isPresented: $reporting, titleVisibility: .visible) {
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
        .presentationDetents([.medium, .large])
    }
}
