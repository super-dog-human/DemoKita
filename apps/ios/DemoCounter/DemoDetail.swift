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

    /// 参加できないときの理由。参加できるときは出さない
    private var note: String? {
        guard demo.isEventDay() else { return "参加できるのは開催日だけです。" }
        guard let distance else { return "現在地を確認できないため、参加できません。位置情報の利用を許可してください。" }
        guard !inRange else { return nil }
        let away = distance < 1000 ? "\(Int(distance.rounded()))m" : String(format: "%.1fkm", distance / 1000)
        return "開始地点から約\(away)離れています。\(Int(demo.radiusMeters))m以内で参加できます。"
    }

    @ViewBuilder private func detail(_ label: String, _ value: String?) -> some View {
        if let value, !value.isEmpty {
            HStack(alignment: .firstTextBaseline) {
                Text(label).foregroundStyle(.secondary).frame(width: 56, alignment: .leading)
                Text(value)
            }
            .font(.subheadline)
        }
    }

    @ViewBuilder private var action: some View {
        if model.isActive(demo) || (model.hasLeft(demo) && !demo.isEventDay()) {
            // 当日の参加中は地図のピンで分かるので、文は出さない
            if demo.isEventDay() {
                Button { Task { if await model.leave(demo) { dismiss() } } } label: { Text("参加を終わる").frame(maxWidth: .infinity) }
                    .buttonStyle(.bordered)
                    .disabled(model.busy)
            } else {
                Label("参加しました", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            }
        } else {
            Button {
                Task { if await model.join(demo) { dismiss() } }
            } label: {
                Text(model.busy ? "確認しています…" : "参加する").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(model.busy || !demo.isEventDay() || !inRange)
            .accessibilityIdentifier("join")
        }
    }

    var body: some View {
        Stack {
            // 半分の高さの画面に収まるように、詰めて並べる。文字を大きくしている人のためにスクロールはできる
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    Text(demo.title).font(.headline)
                    Text(period).font(.subheadline).foregroundStyle(.secondary)
                    detail("主催", demo.organizer)
                    detail("開催地", demo.venue)
                    // Link はアプリ内ではなく、普段使っているブラウザで開く
                    Link("デモカレンダーで見る", destination: demo.sourceUrl.flatMap(URL.init) ?? URL(string: "https://democalendar.jp/")!)
                        .font(.subheadline)
                        .padding(.top, 4)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
            }
            // 主な操作は、親指が届く下の端に置く
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 8) {
                    if !model.isActive(demo), !model.hasLeft(demo) || demo.isEventDay(), let note {
                        Text(note).font(.footnote).foregroundStyle(.secondary)
                    }
                    action.controlSize(.large)
                }
                .padding(.horizontal)
                .padding(.bottom, 12)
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
