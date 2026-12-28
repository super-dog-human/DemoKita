import DemoLogKit
import SwiftUI

struct DemoDetail: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let demo: Demo

    private var distance: Double? { model.position(for: demo).map { demo.distance(to: $0) } }
    private var inRange: Bool { distance.map { $0 <= demo.radiusMeters } ?? false }

    /// 参加できないときの理由。参加できるときは出さない
    private var note: String? {
        guard demo.isEventDay() else { return tr("参加できるのは開催日だけです。") }
        if !demo.isReview, model.locationProblem == .reducedAccuracy { return tr("正確な位置情報がオフのため、参加できません。設定でオンにしてください。") }
        guard let distance else { return tr("現在地を確認できないため、参加できません。位置情報の利用を許可してください。") }
        guard !inRange else { return nil }
        return tr("開始地点から約%1$@離れています。%2$@m以内で参加できます。", Demo.length(distance), "\(Int(demo.radiusMeters))")
    }

    @ViewBuilder private func detail(_ label: String, _ value: String?) -> some View {
        if let value, !value.isEmpty {
            HStack(alignment: .firstTextBaseline) {
                Text(label).foregroundStyle(.secondary).frame(width: 72, alignment: .leading)
                Text(value)
            }
            .font(.subheadline)
            .accessibilityElement(children: .combine)
        }
    }

    @ViewBuilder private var action: some View {
        if model.isActive(demo) || (model.hasLeft(demo) && !demo.isEventDay()) {
            // 当日の参加中は地図のピンで分かるので、文は出さない
            if demo.isEventDay() {
                Button { Task { if await model.leave(demo) {
                        announce(tr("参加を終わりました"))
                        dismiss()
                    } } } label: { Text(tr("参加を終わる")).frame(maxWidth: .infinity) }
                    .buttonStyle(.bordered)
                    .disabled(model.busy)
            } else {
                Label(tr("参加しました"), systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            }
        } else {
            Button {
                Task {
                    if await model.join(demo) {
                        announce(tr("参加しました"))
                        dismiss()
                    }
                }
            } label: {
                Text(model.busy ? tr("確認しています…") : tr("参加する")).frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(model.busy || !demo.isEventDay() || !inRange)
            .accessibilityIdentifier("join")
        }
    }

    var body: some View {
        // 半分の高さの画面に収まるように、詰めて並べる。文字を大きくしている人のためにスクロールはできる
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                // 見出しは付けず、デモ名を上に置く
                Text(demo.title).font(.headline).padding(.top, 12).accessibilityAddTraits(.isHeader)
                Text(demo.period).font(.subheadline).foregroundStyle(.secondary)
                detail(tr("主催"), demo.organizer)
                detail(tr("開催地"), demo.venue)
                // Link はアプリ内ではなく、普段使っているブラウザで開く
                Link(destination: demo.sourceUrl.flatMap(URL.init) ?? URL(string: "https://democalendar.jp/")!) {
                    // 押しやすいように、高さを取る
                    Text(tr("デモカレンダーで見る"))
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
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
                if !demo.isReview, model.locationProblem != nil, demo.isEventDay() { OpenSettingsButton() }
                action.controlSize(.large)
            }
            .padding(.horizontal)
            .padding(.bottom, 12)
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

/// 設定アプリの、このアプリの画面を開く
struct OpenSettingsButton: View {
    @Environment(\.openURL) private var openURL

    var body: some View {
        Button(tr("設定を開く")) {
            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
        }
        .font(.subheadline.bold())
        .frame(minHeight: 44)
    }
}

extension Demo {
    /// 「12月25日 20:00〜23:00」。日をまたぐときは、終了にも日付を付ける
    var period: String {
        let full = Date.FormatStyle.dateTime.month().day().hour().minute().locale(AppLanguage.locale)
        let time = Date.FormatStyle.dateTime.hour().minute().locale(AppLanguage.locale)
        let sameDay = Calendar.current.isDate(startAt, inSameDayAs: endAt)
        return "\(startAt.formatted(full))〜\(endAt.formatted(sameDay ? time : full))"
    }

    static func length(_ meters: Double) -> String {
        meters < 1000 ? "\(Int(meters.rounded()))m" : String(format: "%.1fkm", meters / 1000)
    }
}
