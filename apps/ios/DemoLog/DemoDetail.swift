import DemoLogKit
import SwiftUI

struct DemoDetail: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let demo: Demo
    @State private var headcount: Int?

    private var distance: Double? { model.position(for: demo).map { demo.distance(to: $0) } }
    private var inRange: Bool { distance.map { $0 <= demo.radiusMeters } ?? false }
    /// iPod touch などの小さい画面
    private var compact: Bool { UIScreen.main.bounds.height < 600 }

    /// 参加できないときの理由。参加できるときは出さない
    private var note: String? {
        guard demo.isEventDay() else { return tr("参加できるのは開催日だけです。") }
        if !demo.isReview, model.locationProblem == .reducedAccuracy { return tr("正確な位置情報がオフのため、参加できません。設定でオンにしてください。") }
        guard let distance else { return tr("現在地を確認できないため、参加できません。位置情報の利用を許可してください。") }
        guard !inRange else { return nil }
        return tr("開始地点から約%1$@離れています。%2$@m以内で参加できます。", Demo.length(distance), "\(Int(demo.radiusMeters))")
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: compact ? 12 : 22) {
                HStack(alignment: .top) {
                    Text(demo.title)
                        .font((compact ? Font.title2 : .largeTitle).weight(.bold))
                        .foregroundColor(Theme.ink)
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button { dismiss() } label: {
                        Image(systemName: "xmark")
                            .foregroundColor(Theme.ink)
                            .frame(width: 44, height: 44)
                            .background(Circle().fill(Theme.soft))
                    }
                    .accessibilityLabel(tr("閉じる"))
                }
                row("calendar", demo.day)
                row("clock", demo.hours)
                row("mappin", demo.venue)
                row("person.2", demo.organizer)
                // Link はアプリ内ではなく、普段使っているブラウザで開く
                Link(destination: demo.sourceUrl.flatMap(URL.init) ?? URL(string: "https://democalendar.jp/")!) {
                    Label(tr("デモカレンダーで見る"), systemImage: "arrow.up.right.square")
                        .font(.subheadline)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                Rule()
                if let headcount {
                    VStack(spacing: 8) {
                        Text(tr("今の参加者数")).font(.headline).foregroundColor(Theme.muted)
                        HStack(spacing: 14) {
                            Image(systemName: "person").font(.title2)
                            Text(headcount.formatted())
                                .font(.system(size: compact ? 56 : 80, weight: .bold))
                                .monospacedDigit()
                                .lineLimit(1)
                                .minimumScaleFactor(0.5)
                        }
                        .foregroundColor(Theme.ink)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, compact ? 4 : 48)
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(compact ? 16 : 24)
        }
        // 主な操作は、親指が届く下の端に置く
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 8) {
                if !model.isActive(demo), !model.hasLeft(demo) || demo.isEventDay(), let note {
                    Text(note).font(.footnote).foregroundColor(Theme.muted)
                }
                if !demo.isReview, model.locationProblem != nil, demo.isEventDay() { OpenSettingsButton() }
                action
            }
            .padding(.horizontal, compact ? 16 : 24)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
            .background(Theme.background)
        }
        .background(Theme.background.ignoresSafeArea())
        // 開いている間は、近づいたら押せるようになる
        .task {
            while !Task.isCancelled {
                await model.updateLocation()
                headcount = await model.headcount(of: demo)
                try? await Task.sleep(nanoseconds: 5_000_000_000)
            }
        }
    }

    @ViewBuilder private func row(_ symbol: String, _ value: String?) -> some View {
        if let value, !value.isEmpty {
            HStack(spacing: 14) {
                Image(systemName: symbol).foregroundColor(Theme.green).frame(width: 24).accessibilityHidden(true)
                Text(value).foregroundColor(Theme.ink)
            }
        }
    }

    @ViewBuilder private var action: some View {
        if model.isActive(demo) || (model.hasLeft(demo) && !demo.isEventDay()) {
            if demo.isEventDay() {
                Button { Task { if await model.leave(demo) {
                    announce(tr("参加を終わりました"))
                    dismiss()
                } } } label: {
                    Text(tr("参加を終わる"))
                        .font(.headline)
                        .foregroundColor(Theme.green)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.green, lineWidth: 1.5))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(model.busy)
            } else {
                Label(tr("参加しました"), systemImage: "checkmark.seal").foregroundColor(Theme.green)
            }
        } else {
            let enabled = !model.busy && demo.isEventDay() && inRange
            Button {
                Task {
                    if await model.join(demo) {
                        announce(tr("参加しました"))
                        dismiss()
                    }
                }
            } label: {
                VStack(spacing: 0) {
                    Text("+1").font(.system(size: compact ? 28 : 44, weight: .bold)).accessibilityHidden(true)
                    Text(model.busy ? tr("確認しています…") : tr("参加する")).font(.title3.bold())
                }
                .foregroundColor(.white)
                .frame(maxWidth: .infinity, minHeight: compact ? 72 : 108)
                .background(RoundedRectangle(cornerRadius: 10).fill(enabled ? Theme.green : Theme.muted.opacity(0.45)))
            }
            .buttonStyle(.plain)
            .disabled(!enabled)
            .accessibilityIdentifier("join")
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
    /// 「12月31日」。日をまたぐときは、終了日も付ける
    var day: String {
        let format = Date.FormatStyle.dateTime.month().day().locale(AppLanguage.locale)
        return Calendar.current.isDate(startAt, inSameDayAs: endAt)
            ? startAt.formatted(format) : "\(startAt.formatted(format)) – \(endAt.formatted(format))"
    }

    /// 「13:00 – 15:00」
    var hours: String {
        let format = Date.FormatStyle.dateTime.hour().minute().locale(AppLanguage.locale)
        return "\(startAt.formatted(format)) – \(endAt.formatted(format))"
    }

    /// 一覧に出す、日付と時刻
    var period: String { "\(day) \(hours)" }

    static func length(_ meters: Double) -> String {
        meters < 1000 ? "\(Int(meters.rounded()))m" : String(format: "%.1fkm", meters / 1000)
    }
}
