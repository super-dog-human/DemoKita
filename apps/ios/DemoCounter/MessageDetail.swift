import DemoCounterKit
import SwiftUI

extension MessageCategory {
    var color: Color { self == .urgent ? .red : .blue }
    var symbol: String { self == .urgent ? "exclamationmark.triangle.fill" : "info.circle.fill" }
}

struct MessageDetail: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let message: Message
    @State private var reporting = false
    @State private var reported = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Label(message.category.label, systemImage: message.category.symbol)
                        .font(.subheadline.bold())
                        .foregroundStyle(message.category.color)
                    Text(message.body).font(.title3)
                    Text("\(message.author)\(message.mine ? "・自分" : "")・\(message.postedAt.formatted(date: .omitted, time: .shortened))")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
            }
            .navigationTitle("メッセージ")
            .navigationBarTitleDisplayMode(.inline)
            // 通報などはめったに使わないので、メニューにまとめる
            .toolbar {
                Menu {
                    if message.mine {
                        Button("削除", systemImage: "trash", role: .destructive) {
                            Task {
                                await model.delete(message)
                                dismiss()
                            }
                        }
                    } else {
                        Button(reported ? "通報しました" : "管理者に通報", systemImage: "flag") { reporting = true }
                            .disabled(reported)
                        Button("この投稿者をブロック", systemImage: "hand.raised", role: .destructive) {
                            Task {
                                await model.block(message)
                                dismiss()
                            }
                        }
                    }
                } label: {
                    Label("その他", systemImage: "ellipsis")
                }
            }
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
        .presentationDragIndicator(.visible)
    }
}
