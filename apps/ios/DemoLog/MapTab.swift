import DemoLogKit
import CoreLocation
import SwiftUI

struct MapTab: View {
    @EnvironmentObject private var model: AppModel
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

    /// ピンは投稿から 60 分で消す
    private var pins: [Message] {
        zoomedIn ? model.messages.filter { $0.postedAt > Date.now.addingTimeInterval(-3600) } : []
    }

    var body: some View {
        Group {
            if GoogleMap.available {
                GoogleMap(
                    cells: model.mapCells, showHeatmap: showHeatmap, messages: pins, demos: model.today,
                    joinedIDs: model.activeIDs, here: model.here, focus: focus, appearance: settings.appearance,
                    onRegion: showMessages, onDemo: { show($0) }, onMessages: open
                )
                .ignoresSafeArea()
            } else {
                EmptyNotice(title: tr("地図を表示できません"), symbol: "map", text: tr("Google Maps の API キーが設定されていません。"))
            }
        }
        .onValueChange(of: model.demos) { _ in
            if let region { showMessages(in: region) }
        }
        .safeAreaInset(edge: .top) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    toggleButton(tr("ヒートマップ"), isOn: $showHeatmap, symbol: showHeatmap ? "person.fill" : "person", color: .blue)
                    toggleButton(tr("施設名"), isOn: settings.$shops, symbol: settings.shops ? "building.2.fill" : "building.2", color: .blue)
                    Spacer()
                    // 投稿できるのは参加中だけ
                    if let current = model.current, current.isReview || model.locationProblem == nil {
                        Button { composing = true } label: { roundIcon("pencil", color: .primary) }
                            .accessibilityLabel(tr("投稿"))
                    }
                }
                if let problem = model.locationProblem {
                    HStack(spacing: 12) {
                        Label(problem.title, systemImage: "location.slash.fill")
                        OpenSettingsButton()
                    }
                    .font(.subheadline)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 44)
                    .background(.regularMaterial, in: Capsule())
                } else if model.atVenue {
                    // 集計は 5 分ごとなので、最初の集計までは人数を出さない
                    Text(model.snapshot.map { $0.total > 0 ? tr("参加人数：%@人", $0.total.formatted()) : tr("参加人数：集計中") } ?? tr("参加人数：集計中"))
                        .font(.headline)
                        .padding(8)
                        .background(.thinMaterial, in: Capsule())
                }
            }
            .padding(.leading, 12)
            // 右上の方位磁針のボタンに重ねない
            .padding(.trailing, 72)
        }
        .safeAreaInset(edge: .bottom) {
            // 左下の Google のロゴと、右下の現在地のボタンの間に置く
            Button { listing = true } label: {
                Text(tr("今日のデモ（%@件）", model.today.count.formatted()))
                    .font(.subheadline.bold())
                    .foregroundStyle(Color.primary)
                    .padding(.horizontal, 16)
                    .frame(minHeight: 44)
                    .background(.regularMaterial, in: Capsule())
            }
            .accessibilityInputLabels([tr("今日のデモ")])
            .padding(.bottom, 8)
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
        .task {
            // 位置の送信は 5 分ごとの更新に任せる。地図の最初の表示には、今の位置を使う
            await model.updateLocation()
            await model.loadMessages(unlessRecent: true)
        }
    }

    /// デモの詳細を開き、地図をそのデモへ動かす
    private func show(_ demo: Demo) {
        focus = MapFocus(point: demo.startPoint)
        openedDemo = demo
    }

    /// 地図の左上の、表示を切り替える丸いボタン
    private func toggleButton(_ label: String, isOn: Binding<Bool>, symbol: String, color: Color) -> some View {
        Button { isOn.wrappedValue.toggle() } label: {
            roundIcon(symbol, color: isOn.wrappedValue ? color : .gray)
        }
        .accessibilityLabel(label)
        .accessibilityValue(isOn.wrappedValue ? tr("表示") : tr("非表示"))
    }

    private func roundIcon(_ symbol: String, color: Color) -> some View {
        Image(systemName: symbol)
            .font(.title3)
            .foregroundStyle(color)
            .frame(width: 44, height: 44)
            .background(.regularMaterial, in: Circle())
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
