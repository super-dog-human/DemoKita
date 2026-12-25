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
                    HStack(alignment: .firstTextBaseline) {
                        Image(systemName: message.category.symbol)
                            .foregroundStyle(message.category.color)
                            .accessibilityLabel(message.category.label)
                        Text(message.text)
                    }
                    .font(.title3)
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
                        Button(reported ? "連絡しました" : "管理者に連絡", systemImage: "flag") { reporting = true }
                            .disabled(reported)
                    }
                } label: {
                    Label("その他", systemImage: "ellipsis")
                }
            }
            .confirmationDialog("連絡する理由", isPresented: $reporting, titleVisibility: .visible) {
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
