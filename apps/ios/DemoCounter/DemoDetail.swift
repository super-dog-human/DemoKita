import DemoCounterKit
import SwiftUI

struct DemoDetail: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let demo: Demo

    private var distance: Double? { model.here.map { demo.distance(to: $0) } }
    private var inRange: Bool { distance.map { $0 <= demo.radiusMeters } ?? false }

    private var note: String {
        guard demo.isEventDay() else { return "参加できるのは開催日だけです。" }
        guard let distance else { return "現在地を確認できないため、参加できません。位置情報の利用を許可してください。" }
        guard !inRange else { return "「参加する」を押すと、参加が記録されます。" }
        let away = distance < 1000 ? "\(Int(distance.rounded()))m" : String(format: "%.1fkm", distance / 1000)
        return "開始地点から約\(away)離れています。\(Int(demo.radiusMeters))m以内で参加できます。"
    }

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
                        .disabled(model.busy || !demo.isEventDay() || !inRange)
                        .accessibilityIdentifier("join")
                    }
                } footer: {
                    Text(note)
                }
            }
            .navigationTitle("デモの詳細")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("閉じる") { dismiss() } }
        }
        .presentationDetents([.medium, .large])
        // 開いている間は、近づいたら押せるようになる
        .task {
            while !Task.isCancelled {
                await model.updateLocation()
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }
}
