import DemoLogKit
import CoreLocation
import SwiftUI

struct MapTab: View {
    @EnvironmentObject private var model: AppModel
    /// 地図のタブを表示している
    let active: Bool
    /// 端末がダークモードか
    let systemDark: Bool
    /// 表示中に、地図のタブがもう一度押された回数
    let reselected: Int
    @State private var openedDemo: Demo?
    /// 選んだデモへ地図を動かす指示
    @State private var focus: MapFocus?
    @State private var openedMessage: Message?
    /// ピンが重なっていて、どれを開くか選ぶとき
    @State private var choices: [Message]?
    @State private var choosing = false
    @State private var shownCounts: [String: Int] = [:]
    @State private var composing = false
    @State private var listing = false
    /// 一覧で選んだデモ。一覧を閉じてから詳細を開く
    @State private var picked: Demo?
    /// 広い範囲を表示しているときは、メッセージのピンを出さない
    @State private var zoomedIn = false
    @State private var region: MapRegion?
    private var settings = MapSettings()
    @AppStorage("showHeatmap") private var showHeatmap = true
    /// 地図の表示の切り替えを開いているか
    @State private var showingLayers = false

    // Xcode 26 は、非公開の値があると、自動で作る初期化も非公開にする
    init(active: Bool, systemDark: Bool, reselected: Int) {
        self.active = active
        self.systemDark = systemDark
        self.reselected = reselected
    }

    private var pins: [Message] {
        zoomedIn ? model.messages.filter(\.isOnMap) : []
    }

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                // 地図はステータスバーの後ろまで広げる。上に重ねる部品は、ステータスバーを避けたままにする
                map
                    .ignoresSafeArea(.container, edges: .top)
                // 切り替えの外を押したら閉じる
                if showingLayers {
                    Color.black.opacity(0.001)
                        .ignoresSafeArea(.container, edges: .top)
                        .onTapGesture { showingLayers = false }
                        .accessibilityHidden(true)
                }
                VStack(spacing: 0) {
                    // 1 つにまとめた部品は、親で隠しても読み上げの対象に残るので、ほかのタブでは作らない
                    if active, let current = model.current { header(current) }
                    HStack(alignment: .top) {
                        Spacer()
                        layers
                    }
                    .padding(12)
                    problemBanner
                }
                .frame(maxHeight: .infinity, alignment: .top)
            }
            .overlay(alignment: .bottomTrailing) { corner }
            // 参加中は、今日のデモの一覧のボタンを出さず、地図を広く見せる
            .overlay(alignment: .bottom) { if model.current == nil { listButton } }
        }
        .overlay {
            if choosing {
                MessageChooser(messages: choices ?? []) { message in
                    choosing = false
                    openedMessage = message
                }
            }
        }
        .sheet(isPresented: $listing, onDismiss: {
            if let picked { show(picked) }
            picked = nil
        }) {
            DemoList { demo in
                picked = demo
                listing = false
            }
            .sheetContent()
        }
        .sheet(isPresented: $composing) { ComposeView().sheetContent() }
        .sheet(item: $openedDemo) { DemoDetail(demo: $0).sheetContent() }
        .sheet(item: $openedMessage) { MessageDetail(message: $0).sheetContent() }
        // ほかの部品を押したら、切り替えは閉じる
        .onValueChange(of: active) { _ in
            showingLayers = false
            choosing = false
        }
        .onValueChange(of: reselected) { _ in showingLayers = false }
        .onValueChange(of: model.mapRequest?.id) { _ in focus = model.mapRequest }
        // 日付が変わるなどで今日のデモが入れ替わったら、地図を動かさなくても対象を選び直す
        .onValueChange(of: model.today.map(\.id)) { _ in if let region { showMessages(in: region) } }
        .task(id: active) {
            model.mapVisible = active
            guard active else { return }
            // 位置の送信は 5 分ごとの更新に任せる。地図の最初の表示には、今の位置を使う
            await model.updateLocation()
            await model.loadMessages(unlessRecent: true)
            await model.reloadMap()
        }
    }

    @ViewBuilder private var map: some View {
        if GoogleMap.available {
            GoogleMap(
                cells: model.mapCells, showHeatmap: showHeatmap, messages: pins, demos: model.historyChecked ? model.today : [],
                joinedIDs: model.activeIDs, here: model.here, focus: focus, appearance: settings.appearance(systemDark: systemDark),
                topInset: model.current == nil ? 64 : 116,
                onRegion: showMessages, onDemo: { show($0) }, onMessages: open
            )
        } else {
            EmptyNotice(title: tr("地図を表示できません"), symbol: "map", text: tr("Google Maps の API キーが設定されていません。"))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    /// 参加中のデモと、今の参加人数。押すとデモの詳細を開く
    private func header(_ demo: Demo) -> some View {
        Button { show(demo) } label: {
            HStack(spacing: 8) {
                Circle().fill(Theme.green).frame(width: 8, height: 8)
                Text(demo.title).font(.headline).foregroundColor(Theme.ink).lineLimit(1)
                Spacer()
                // 最初の集計の前と、数える人がいない間（登録し直した端末だけのときなど）は出さない
                if let headcount = model.currentCount {
                    Image(systemName: "person.fill").foregroundColor(Theme.green)
                    // 桁が増えても人数は省略せず、デモ名の方を縮める
                    HeaderCount(demoID: demo.id, value: headcount, last: $shownCounts)
                        .id(demo.id)
                        .font(.title2.weight(.bold))
                        .foregroundColor(Theme.ink)
                }
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 44)
            .background(RoundedRectangle(cornerRadius: 12).fill(Theme.background).shadow(color: .black.opacity(0.15), radius: 4, y: 2))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 12)
        .padding(.top, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel([tr("参加中"), demo.title, model.currentCount.map { tr("参加人数：%@人", $0.formatted()) }]
            .compactMap { $0 }.joined(separator: "、"))
    }

    /// 地図に重ねる表示の切り替え。標準のメニューは選ぶと閉じるので、自分で描く
    private var layers: some View {
        VStack(alignment: .trailing, spacing: 8) {
            Button { showingLayers.toggle() } label: {
                RoundIcon(symbol: "square.3.stack.3d")
            }
            .accessibilityLabel(tr("地図の表示"))
            if showingLayers {
                VStack(spacing: 0) {
                    Toggle(tr("施設名"), isOn: settings.$shops).frame(minHeight: 48)
                    Rule()
                    Toggle(tr("ヒートマップ"), isOn: $showHeatmap).frame(minHeight: 48)
                }
                .toggleStyle(FlatToggleStyle())
                .font(.subheadline)
                .foregroundColor(Theme.ink)
                .padding(.horizontal, 14)
                .frame(minWidth: 160)
                // 幅は、長いほうの名前に合わせる（言語で長さが違う）
                .fixedSize(horizontal: true, vertical: false)
                .background(RoundedRectangle(cornerRadius: 12).fill(Theme.background).shadow(color: .black.opacity(0.2), radius: 6, y: 2))
            }
        }
    }

    @ViewBuilder private var problemBanner: some View {
        if let problem = model.locationProblem {
            HStack(spacing: 12) {
                Label(problem.title, systemImage: "location.slash.fill")
                OpenSettingsButton()
                    .simultaneousGesture(TapGesture().onEnded { showingLayers = false })
            }
            .font(.subheadline)
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .background(Capsule().fill(Theme.background))
            .overlay(Capsule().stroke(Theme.line))
            .padding(.horizontal, 12)
        }
    }

    /// 右下の、現在地に戻るボタンと投稿のボタン
    private var corner: some View {
        VStack(alignment: .trailing, spacing: 16) {
            Button {
                showingLayers = false
                Task {
                    await model.updateLocation()
                    if let here = model.here { focus = MapFocus(point: here) }
                }
            } label: { RoundIcon(symbol: "scope") }
            .accessibilityLabel(tr("現在地"))
            // 投稿できるのは参加中だけ
            if let current = model.current, current.isReview || model.locationProblem == nil {
                Button {
                    showingLayers = false
                    composing = true
                } label: {
                    Label(tr("投稿"), systemImage: "plus.bubble")
                        .font(.headline)
                        .foregroundColor(Theme.onGreen)
                        .padding(.horizontal, 22)
                        .frame(minHeight: 54)
                        .background(Capsule().fill(Theme.greenFill).shadow(color: .black.opacity(0.2), radius: 4, y: 2))
                }
            }
        }
        .padding(14)
    }

    /// 今日のデモの一覧を開くボタン。一覧はシートで出るので、下の帯につなげず、地図に浮かべる
    private var listButton: some View {
        Button {
            showingLayers = false
            listing = true
        } label: {
            Text(tr("今日のデモ（%@件）", model.today.count.formatted()))
                .font(.subheadline.bold())
                .foregroundColor(Theme.ink)
                .padding(.horizontal, 16)
                .frame(minHeight: 44)
                .background(Capsule().fill(Theme.background).shadow(color: .black.opacity(0.2), radius: 4, y: 2))
        }
        .buttonStyle(.plain)
        .accessibilityInputLabels([tr("今日のデモ")])
        // 右下の現在地のボタンと、高さの中心をそろえる
        .padding(.bottom, 16)
    }

    /// デモの詳細を開き、地図をそのデモへ動かす
    private func show(_ demo: Demo) {
        // 閉じている途中のシートがあるうちは開かない(iOS 15 は開閉を繰り返し続ける)
        guard openedDemo == nil, openedMessage == nil else { return }
        showingLayers = false
        focus = MapFocus(point: demo.startPoint)
        openedDemo = demo
    }

    /// 押した場所のメッセージを開く。重なっていれば選んでもらう
    private func open(_ messages: [Message]) {
        // 閉じている途中のシートがあるうちは開かない(iOS 15 は開閉を繰り返し続ける)
        guard openedDemo == nil, openedMessage == nil else { return }
        if messages.count == 1 {
            openedMessage = messages[0]
        } else {
            choices = messages
            choosing = true
        }
    }

    /// 南北がおよそ 5km 以内の表示なら、画面内のデモのメッセージを読み込む
    private func showMessages(in region: MapRegion) {
        self.region = region
        // 分布は、画面の中心に近いデモから 20 件まで読み込む
        let near = model.today
            .filter {
                abs($0.startPoint.latitude - region.center.latitude) < region.latitudeSpan
                    && abs($0.startPoint.longitude - region.center.longitude) < region.longitudeSpan
            }
            .sorted {
                hypot($0.startPoint.latitude - region.center.latitude, $0.startPoint.longitude - region.center.longitude)
                    < hypot($1.startPoint.latitude - region.center.latitude, $1.startPoint.longitude - region.center.longitude)
            }
        Task { await model.showHeatmap(of: Set(near.prefix(20).map(\.id))) }
        zoomedIn = region.latitudeSpan < 0.045
        let visible = model.today.filter {
            zoomedIn && abs($0.startPoint.latitude - region.center.latitude) < region.latitudeSpan
                && abs($0.startPoint.longitude - region.center.longitude) < region.longitudeSpan
        }
        let ids = Set(visible.map(\.id))
        guard ids != model.visibleDemoIDs else { return }
        model.visibleDemoIDs = ids
        Task { await model.loadMessages() }
    }
}

extension Point {
    var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: latitude, longitude: longitude) }
}

extension Message {
    /// 地図のピンは、投稿から 60 分で消す
    var isOnMap: Bool { postedAt > Date.now.addingTimeInterval(-3600) }
}

/// 重なったピンの中から選ぶ一覧。標準のダイアログは、長い本文の途中を省くので、自分で描く
private struct MessageChooser: View {
    let messages: [Message]
    /// 選ばずに閉じるときは nil
    let choose: (Message?) -> Void

    private let rowHeight: CGFloat = 52

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.black.opacity(0.3)
                .onTapGesture { choose(nil) }
                .accessibilityHidden(true)
            VStack(spacing: 8) {
                VStack(spacing: 0) {
                    Text(tr("どれを開きますか？"))
                        .font(.footnote)
                        .foregroundColor(Theme.muted)
                        .padding(.vertical, 12)
                        .accessibilityAddTraits(.isHeader)
                    ScrollView {
                        VStack(spacing: 0) {
                            ForEach(messages) { message in
                                Rule()
                                Button { choose(message) } label: {
                                    Text(message.text.replacingOccurrences(of: "\n", with: " "))
                                        .lineLimit(1)
                                        .truncationMode(.tail)
                                        .foregroundColor(message.category == .urgent ? Theme.red : Theme.ink)
                                        .frame(maxWidth: .infinity, minHeight: rowHeight - 1, alignment: .leading)
                                        .padding(.horizontal, 16)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    // 多いときは、6 件分の高さでスクロールする
                    .frame(height: CGFloat(min(messages.count, 6)) * rowHeight)
                }
                .background(RoundedRectangle(cornerRadius: 14).fill(Theme.card))
                Button { choose(nil) } label: {
                    Text(tr("キャンセル"))
                        .font(.body.weight(.semibold))
                        .foregroundColor(Theme.ink)
                        .frame(maxWidth: .infinity, minHeight: rowHeight)
                        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.card))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .padding(8)
        }
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { choose(nil) }
    }
}

/// 見出しの参加人数。増えたときは、参加したときと同じように数字を回す
private struct HeaderCount: View {
    let demoID: String
    let value: Int
    /// デモごとに、最後に見せた人数。ほかのタブにいる間に増えた分も、戻ったときに回す
    @Binding private var last: [String: Int]
    @State private var shown: Int

    init(demoID: String, value: Int, last: Binding<[String: Int]>) {
        self.demoID = demoID
        self.value = value
        _last = last
        _shown = State(initialValue: min(last.wrappedValue[demoID] ?? value, value))
    }

    var body: some View {
        RollingNumber(value: shown)
            .task(id: value) {
                if shown < value {
                    // 画面が出た直後でも、変わる様子が見えるようにする
                    try? await Task.sleep(nanoseconds: 300_000_000)
                    guard !Task.isCancelled else { return }
                    withAnimation(UIAccessibility.isReduceMotionEnabled ? nil : .spring(response: 0.6, dampingFraction: 0.75)) {
                        shown = value
                    }
                } else {
                    shown = value
                }
                last[demoID] = value
            }
    }
}
