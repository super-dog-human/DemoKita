import DemoLogKit
import CoreLocation
import SwiftUI

struct MapTab: View {
    @EnvironmentObject private var model: AppModel
    /// 地図のタブを表示している
    let active: Bool
    @State private var openedDemo: Demo?
    /// 選んだデモへ地図を動かす指示
    @State private var focus: MapFocus?
    @State private var openedMessage: Message?
    /// ピンが重なっていて、どれを開くか選ぶとき
    @State private var choices: [Message]?
    @State private var choosing = false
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
    @State private var systemDark = MapSettings.systemDark
    /// 画面の配色を固定していると切り替わりの通知が来ないので、ときどき読む
    private let appearanceCheck = Timer.publish(every: 2, on: .main, in: .common).autoconnect()

    // Xcode 26 は、非公開の値があると、自動で作る初期化も非公開にする
    init(active: Bool) {
        self.active = active
    }

    /// ピンは投稿から 60 分で消す
    private var pins: [Message] {
        zoomedIn ? model.messages.filter { $0.postedAt > Date.now.addingTimeInterval(-3600) } : []
    }

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                // 地図はステータスバーの後ろまで広げる。上に重ねる部品は、ステータスバーを避けたままにする
                map
                    .overlay(alignment: .top) { statusBarShade }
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
            // 参加中は、今日のデモの一覧の代わりに、地図を広く見せる
            if model.current == nil { listBar }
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
        .confirmationDialog(tr("どれを開きますか？"), isPresented: $choosing, titleVisibility: .visible, presenting: choices) { choices in
            ForEach(choices) { message in
                Button(message.text.replacingOccurrences(of: "\n", with: " ")) { openedMessage = message }
            }
        }
        .sheet(isPresented: $composing) { ComposeView().sheetContent() }
        .sheet(item: $openedDemo) { DemoDetail(demo: $0).sheetContent() }
        .sheet(item: $openedMessage) { MessageDetail(message: $0).sheetContent() }
        .onValueChange(of: active) { _ in
            showingLayers = false
            systemDark = MapSettings.systemDark
        }
        .onReceive(appearanceCheck) { _ in systemDark = MapSettings.systemDark }
        .task(id: active) {
            guard active else { return }
            // 位置の送信は 5 分ごとの更新に任せる。地図の最初の表示には、今の位置を使う
            await model.updateLocation()
            await model.loadMessages(unlessRecent: true)
        }
    }

    /// 暗い地図では、ステータスバーの黒い文字が読めないので、後ろを薄く明るくする
    @ViewBuilder private var statusBarShade: some View {
        if settings.isDark(systemDark: systemDark) {
            LinearGradient(stops: [
                .init(color: Theme.background.opacity(0.95), location: 0),
                .init(color: Theme.background.opacity(0.9), location: 0.7),
                .init(color: Theme.background.opacity(0), location: 1),
            ], startPoint: .top, endPoint: .bottom)
                .frame(height: 72)
                .allowsHitTesting(false)
        }
    }

    @ViewBuilder private var map: some View {
        if GoogleMap.available {
            GoogleMap(
                cells: model.mapCells, showHeatmap: showHeatmap, messages: pins, demos: model.today,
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
                    Text(headcount.formatted())
                        .font(.title2.weight(.bold))
                        .monospacedDigit()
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
                    Toggle(tr("ヒートマップ"), isOn: $showHeatmap).frame(minHeight: 48)
                    Rule()
                    Toggle(tr("施設名"), isOn: settings.$shops).frame(minHeight: 48)
                }
                .toggleStyle(SwitchToggleStyle(tint: Theme.green))
                .foregroundColor(Theme.ink)
                .padding(.horizontal, 16)
                .frame(width: 230)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color.white).shadow(color: .black.opacity(0.2), radius: 6, y: 2))
            }
        }
    }

    @ViewBuilder private var problemBanner: some View {
        if let problem = model.locationProblem {
            HStack(spacing: 12) {
                Label(problem.title, systemImage: "location.slash.fill")
                OpenSettingsButton()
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
                Task {
                    await model.updateLocation()
                    if let here = model.here { focus = MapFocus(point: here) }
                }
            } label: { RoundIcon(symbol: "scope") }
            .accessibilityLabel(tr("現在地"))
            // 投稿できるのは参加中だけ
            if let current = model.current, current.isReview || model.locationProblem == nil {
                Button { composing = true } label: {
                    Label(tr("投稿"), systemImage: "plus.bubble")
                        .font(.headline)
                        .foregroundColor(.white)
                        .padding(.horizontal, 22)
                        .frame(minHeight: 54)
                        .background(Capsule().fill(Theme.green).shadow(color: .black.opacity(0.2), radius: 4, y: 2))
                }
            }
        }
        .padding(14)
    }

    private var listBar: some View {
        VStack(spacing: 0) {
            Rule()
            Button { listing = true } label: {
                HStack {
                    Text(tr("今日のデモ（%@件）", model.today.count.formatted())).font(.subheadline.bold())
                    Spacer()
                    Image(systemName: "chevron.up").font(.footnote.bold())
                }
                .foregroundColor(Theme.ink)
                .padding(.horizontal, 20)
                .frame(minHeight: 52)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityInputLabels([tr("今日のデモ")])
        }
    }

    /// デモの詳細を開き、地図をそのデモへ動かす
    private func show(_ demo: Demo) {
        focus = MapFocus(point: demo.startPoint)
        openedDemo = demo
    }

    /// 押した場所のメッセージを開く。重なっていれば選んでもらう
    private func open(_ messages: [Message]) {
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
