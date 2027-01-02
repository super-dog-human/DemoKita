import DemoKitaKit
import SwiftUI

/// 参加履歴を見るだけの画面。参加は地図のピンから行う
struct RecordTab: View {
    @EnvironmentObject private var model: AppModel
    /// 詳細を開いている行
    @State private var opened: Opened?
    @State private var opening = false

    private struct Opened: Identifiable {
        let demo: Demo
        let record: Participation
        var id: String { demo.id }
    }

    private struct Month: Identifiable {
        let id: String
        var items: [Participation]
    }

    /// 新しい順の履歴を、月ごとに分ける
    private var months: [Month] {
        let format = Date.FormatStyle.dateTime.year().month(.wide).locale(AppLanguage.locale)
        var result: [Month] = []
        for item in model.history.sorted(by: { $0.joinedAt > $1.joinedAt }) {
            let title = item.joinedAt.formatted(format)
            if result.last?.id == title {
                result[result.count - 1].items.append(item)
            } else {
                result.append(Month(id: title, items: [item]))
            }
        }
        return result
    }

    var body: some View {
        List {
            if !model.history.isEmpty {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(model.history.count.formatted()).font(.system(size: 64, weight: .bold)).monospacedDigit()
                    Text(tr("回の参加")).font(.subheadline.bold())
                }
                .foregroundColor(Theme.ink)
                .padding(.top, 8)
                .accessibilityElement(children: .combine)
                .modifier(Row())
                ForEach(months) { month in
                    Text(month.id)
                        .font(.subheadline.bold())
                        .foregroundColor(Theme.green)
                        .padding(.top, 8)
                        .accessibilityAddTraits(.isHeader)
                        .modifier(Row(separator: false))
                    ForEach(month.items) { item in
                        Button { open(item) } label: { row(item).contentShape(Rectangle()) }
                            .buttonStyle(.plain)
                            .modifier(Row())
                    }
                }
            }
        }
        .listStyle(.plain)
        .themedList()
        .overlay {
            if model.history.isEmpty {
                EmptyNotice(title: tr("参加履歴はまだありません"), symbol: "checkmark.seal", text: tr("地図のデモのピンから参加できます"))
            }
        }
        .refreshable { await model.refresh() }
        .resetsRefreshOnReturn()
        .sheet(item: $opened) { DemoDetail(demo: $0.demo, record: $0.record).sheetContent() }
    }

    private func open(_ item: Participation) {
        // 閉じている途中のシートが残る間に差し替えると、iOS 15 は開閉を繰り返し続ける
        guard !opening, opened == nil else { return }
        opening = true
        Task {
            if let demo = await model.demo(of: item) { opened = Opened(demo: demo, record: item) }
            opening = false
        }
    }

    private func row(_ item: Participation) -> some View {
        HStack(spacing: 14) {
            VStack(spacing: 0) {
                Text(item.joinedAt, format: .dateTime.month(.abbreviated).locale(AppLanguage.locale))
                    .font(.caption)
                    .foregroundColor(Theme.muted)
                Text("\(Calendar.current.component(.day, from: item.joinedAt))")
                    .font(.system(size: 32, weight: .bold))
                    .foregroundColor(Theme.ink)
            }
            .frame(width: 54)
            Theme.line.frame(width: 1, height: 44)
            VStack(alignment: .leading, spacing: 8) {
                Text(item.title).font(.headline).foregroundColor(Theme.ink)
                HStack(spacing: 8) {
                    Text(item.joinedAt, format: .dateTime.hour().minute().locale(AppLanguage.locale)).monospacedDigit()
                    if let total = item.total {
                        HStack(spacing: 4) {
                            Image(systemName: "person.fill").foregroundColor(Theme.green)
                            Text(total.formatted())
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(tr("参加人数：%@人", total.formatted()))
                    } else {
                        Text(tr("集計中"))
                    }
                }
                .font(.caption)
                .foregroundColor(Theme.muted)
            }
            Spacer(minLength: 8)
            Image(systemName: "checkmark.seal.fill").foregroundColor(Theme.green).accessibilityHidden(true)
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }

    private struct Row: ViewModifier {
        var separator = true

        func body(content: Content) -> some View {
            content
                .listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 8, trailing: 20))
                .listRowBackground(Theme.background)
                .listRowSeparator(.hidden, edges: .top)
                .listRowSeparator(separator ? .visible : .hidden, edges: .bottom)
                .listRowSeparatorTint(Theme.line)
                .fullWidthSeparator()
        }
    }
}
