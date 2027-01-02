import DemoKitaKit
import SwiftUI

/// 今日のデモを近い順に並べる。地図のピンを探さなくても選べるようにする
struct DemoList: View {
    @EnvironmentObject private var model: AppModel
    let choose: (Demo) -> Void

    private var demos: [Demo] {
        guard let here = model.here else { return model.today.sorted { $0.startAt < $1.startAt } }
        return model.today.sorted { $0.distance(to: here) < $1.distance(to: here) }
    }

    var body: some View {
        Stack {
            List(demos) { demo in
                Button { choose(demo) } label: { row(demo) }
                    .buttonStyle(.plain)
                    .listRowBackground(Theme.background)
            }
            .listStyle(.plain)
            .themedList()
            .overlay {
                if demos.isEmpty { Text(tr("今日のデモはありません")).foregroundStyle(.secondary) }
            }
            .navigationTitle(tr("今日のデモ（%@件）", model.today.count.formatted()))
            .navigationBarTitleDisplayMode(.inline)
        }
        .halfSheet()
    }

    private func row(_ demo: Demo) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(demo.title).lineLimit(2)
            Text([demo.period, model.here.map { Demo.length(demo.distance(to: $0)) }, model.isActive(demo) ? tr("参加中") : nil]
                .compactMap { $0 }.joined(separator: "・"))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
    }
}
