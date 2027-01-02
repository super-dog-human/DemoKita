import DemoKitaKit
import SwiftUI

struct DemoDetail: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let demo: Demo
    /// 参加履歴から開いたときの記録
    var record: Participation?
    @State private var headcount: Int?
    /// 参加の操作をしてから閉じるまで。この間は、ボタンを差し替えない
    @State private var joining = false
    /// 参加できた後。「参加しました」を見せてから、画面を閉じる
    @State private var counted = false

    private var distance: Double? { model.position(for: demo).map { demo.distance(to: $0) } }
    private var inRange: Bool { distance.map { $0 <= demo.radiusMeters } ?? false }
    /// iPod touch などの小さい画面
    private var compact: Bool { UIScreen.main.bounds.height < 600 }

    private enum Request: String, Identifiable {
        case correction, report
        var id: String { rawValue }
    }

    @State private var requesting: Request?

    private func link(_ request: Request, _ title: String, _ icon: String) -> some View {
        Button { requesting = request } label: {
            Label(title, systemImage: icon)
                .font(.subheadline)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
    }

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
                Text(demo.title)
                    .font((compact ? Font.title2 : .largeTitle).weight(.bold))
                    .foregroundColor(Theme.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityAddTraits(.isHeader)
                row("calendar", demo.day)
                row("clock", demo.hours)
                row("mappin", demo.venue)
                row("person.2.fill", demo.organizer)
                if !demo.isReview {
                    HStack(spacing: 20) {
                        link(.correction, tr("修正を依頼"), "square.and.pencil")
                        link(.report, tr("このデモを報告"), "flag")
                    }
                }
                Rule()
                if let headcount {
                    VStack(spacing: 8) {
                        Text(tr("ただいまの参加者数")).font(.headline).foregroundColor(Theme.muted)
                        HStack(spacing: 14) {
                            Image(systemName: "person.fill").font(.title2).foregroundColor(Theme.green)
                            RollingNumber(value: headcount)
                                .font(.system(size: compact ? 56 : 80, weight: .bold))
                        }
                        .foregroundColor(Theme.ink)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, compact ? 4 : 48)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(tr("参加人数：%@人", headcount.formatted()))
                } else if let record, !demo.isEventDay() {
                    // 終わったデモは、確定した人数を出す
                    VStack(spacing: 8) {
                        Text(tr("参加者数")).font(.headline).foregroundColor(Theme.muted)
                        if let total = record.total {
                            HStack(spacing: 14) {
                                Image(systemName: "person.fill").font(.title2).foregroundColor(Theme.green)
                                Text(total.formatted())
                                    .font(.system(size: compact ? 56 : 80, weight: .bold))
                                    .monospacedDigit()
                            }
                            .foregroundColor(Theme.ink)
                        } else {
                            Text(tr("集計中")).font(.title2.bold()).foregroundColor(Theme.ink)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, compact ? 4 : 48)
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(compact ? 16 : 24)
        }
        // ほかのシートと同じく、下に引いて閉じる
        .dragIndicator()
        .sheet(item: $requesting) { request in
            // 入力の途中で、下に引いて閉じないようにする
            Group {
                switch request {
                case .correction: CorrectionView(demo: demo)
                case .report: ReportDemoView(demo: demo)
                }
            }
            .sheetContent().environmentObject(model).interactiveDismissDisabled()
        }
        // 主な操作は、親指が届く下の端に置く
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 8) {
                if !counted, !model.isActive(demo), !model.hasLeft(demo) || demo.isEventDay(), let note {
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
            var fetched = Date.distantPast
            while !Task.isCancelled {
                await model.updateLocation()
                // 人数は 5 分ごとの集計なので、開いたときと、その後は 5 分ごとに読む
                if -fetched.timeIntervalSinceNow >= 300 {
                    let latest = await model.headcount(of: demo)
                    fetched = .now
                    // 増えた数字を、参加前の集計で戻さない
                    if !counted { headcount = latest ?? headcount }
                }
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
            // 幅の狭い端末でも、開催日時が 1 行に収まるようにする
            .font(compact ? .subheadline : .body)
        }
    }

    private func join() async {
        joining = true
        // 人数を読み終える前に押されても増やせるように、ここで読んでおく
        var before = headcount
        if before == nil { before = await model.headcount(of: demo) }
        headcount = before
        guard let increased = await model.join(demo) else {
            joining = false
            return
        }
        announce(tr("参加しました"))
        // 数字を回すのは、サーバーが人数に数えたときだけ。参加済みや当日の再登録では回さない
        if increased, let before {
            model.countMyself(in: demo, total: before + 1)
            withAnimation(UIAccessibility.isReduceMotionEnabled ? nil : .spring(response: 0.6, dampingFraction: 0.75)) {
                headcount = before + 1
            }
            // 数字が回り終わってから、ボタンの表示を変える
            try? await Task.sleep(nanoseconds: 800_000_000)
        }
        counted = true
        try? await Task.sleep(nanoseconds: 1_000_000_000)
        dismiss()
    }

    @ViewBuilder private var action: some View {
        if counted {
            Label(tr("参加しました"), systemImage: "checkmark.seal")
                .font(.title3.bold())
                .foregroundColor(Theme.green)
                .frame(maxWidth: .infinity, minHeight: compact ? 72 : 108)
        } else if !joining, model.isActive(demo) || (model.hasLeft(demo) && !demo.isEventDay()) {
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
            let enabled = !model.busy && (joining || (demo.isEventDay() && inRange))
            Button {
                Task { await join() }
            } label: {
                VStack(spacing: 0) {
                    Text("+1").font(.system(size: compact ? 38 : 64, weight: .black)).accessibilityHidden(true)
                    Text(model.busy ? tr("確認しています…") : tr("参加する")).font(.subheadline.bold())
                }
                .foregroundColor(enabled ? Theme.onGreen : .white)
                .frame(maxWidth: .infinity, minHeight: compact ? 108 : 170)
                .background(RoundedRectangle(cornerRadius: 10).fill(enabled ? Theme.greenFill : Color.gray.opacity(0.45)))
            }
            .buttonStyle(.plain)
            .disabled(!enabled || joining)
            .accessibilityIdentifier("join")
        }
    }
}

/// 数字が変わると、変わった桁が下から回って入れ替わる。iOS 15 でも同じ動きにする
struct RollingNumber: View {
    let value: Int

    var body: some View {
        let digits = Array(value.formatted())
        HStack(spacing: 0) {
            // 右の桁から数えて、同じ位の字を見分ける。桁が増えても、下の位は同じ位のまま回る
            ForEach(Array((0..<digits.count).reversed()), id: \.self) { place in
                let digit = digits[digits.count - 1 - place]
                ZStack {
                    Text(String(digit))
                        .monospacedDigit()
                        .id(digit)
                        .transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity),
                                                removal: .move(edge: .top).combined(with: .opacity)))
                }
                .clipped()
            }
        }
        .lineLimit(1)
        .fixedSize()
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
    /// 「2026年12月31日」。日をまたぐときは、終了日も付ける
    var day: String {
        let format = Date.FormatStyle.dateTime.year().month().day().locale(AppLanguage.locale)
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
