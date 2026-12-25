import DemoCounterKit
import SwiftUI

struct DemoDetail: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let demo: Demo

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(demo.title).font(.title3.bold())
                    LabeledContent("開始") { Text(demo.startAt, format: .dateTime.month().day().hour().minute()) }
                    LabeledContent("終了") { Text(demo.endAt, format: .dateTime.month().day().hour().minute()) }
                    if let source = demo.sourceUrl, let url = URL(string: source) {
                        Link("掲載元を開く", destination: url)
                    }
                }
                Section {
                    if model.hasJoined(demo) {
                        Label("参加認証しました", systemImage: "checkmark.seal.fill").foregroundStyle(.green)
                    } else {
                        Button {
                            Task { await model.join(demo) }
                        } label: {
                            Text(model.busy ? "確認しています…" : "参加する").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(model.busy || !demo.isEventDay())
                        .accessibilityIdentifier("join")
                    }
                } footer: {
                    Text(demo.isEventDay()
                         ? "開始地点の近くで「参加する」を押すと、参加が記録されます。"
                         : "参加できるのは開催日だけです。")
                }
            }
            .navigationTitle("デモの詳細")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("閉じる") { dismiss() } }
        }
        .presentationDetents([.medium, .large])
    }
}
