import DemoCounterKit
import SwiftUI

struct DemoDetail: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let demo: Demo

    private var distance: Double? { model.here.map { demo.distance(to: $0) } }
    private var inRange: Bool { distance.map { $0 <= demo.radiusMeters } ?? false }

    /// 「12月25日 20:00〜23:00」。日をまたぐときは、終了にも日付を付ける
    private var period: String {
        let full = Date.FormatStyle.dateTime.month().day().hour().minute()
        let sameDay = Calendar.current.isDate(demo.startAt, inSameDayAs: demo.endAt)
        return "\(demo.startAt.formatted(full))〜\(demo.endAt.formatted(sameDay ? .dateTime.hour().minute() : full))"
    }

    private var note: String {
        guard demo.isEventDay() else { return "参加できるのは開催日だけです。" }
        guard let distance else { return "現在地を確認できないため、参加できません。位置情報の利用を許可してください。" }
        guard !inRange else {
            return model.hasLeft(demo) ? "参加を終わりました。「参加する」を押すと、参加中に戻ります。" : "「参加する」を押すと、参加が記録されます。"
        }
        let away = distance < 1000 ? "\(Int(distance.rounded()))m" : String(format: "%.1fkm", distance / 1000)
        return "開始地点から約\(away)離れています。\(Int(demo.radiusMeters))m以内で参加できます。"
    }

    var body: some View {
        Stack {
            List {
                Section {
                    Text(demo.title).font(.title3.bold())
                    HStack {
                        Text("日時")
                        Spacer()
                        Text(period).foregroundStyle(.secondary)
                    }
                    // Link はアプリ内ではなく、普段使っているブラウザで開く
                    Link("デモカレンダーで見る", destination: demo.sourceUrl.flatMap(URL.init) ?? URL(string: "https://democalendar.jp/")!)
                }
                Section {
                    if model.isActive(demo) || (model.hasLeft(demo) && !demo.isEventDay()) {
                        Label(demo.isEventDay() ? "参加中です" : "参加しました", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                        if demo.isEventDay() {
                            Button("参加を終わる") { Task { await model.leave(demo) } }
                                .disabled(model.busy)
                        }
                    } else {
                        Button {
                            Task { if await model.join(demo) { dismiss() } }
                        } label: {
                            Text(model.busy ? "確認しています…" : "参加する").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .disabled(model.busy || !demo.isEventDay() || !inRange)
                        .accessibilityIdentifier("join")
                        // 行の枠を出さず、ボタンだけを置く
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                    }
                } footer: {
                    if !model.isActive(demo), !model.hasLeft(demo) || demo.isEventDay() { Text(note) }
                }
            }
            .navigationTitle("デモの詳細")
            .navigationBarTitleDisplayMode(.inline)
        }
        .halfSheet()
        // 開いている間は、近づいたら押せるようになる
        .task {
            while !Task.isCancelled {
                await model.updateLocation()
                try? await Task.sleep(nanoseconds: 5_000_000_000)
            }
        }
    }
}
