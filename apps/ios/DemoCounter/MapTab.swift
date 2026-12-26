import DemoCounterKit
import CoreLocation
import SwiftUI

struct MapTab: View {
    @EnvironmentObject private var model: AppModel
    @State private var openedDemo: Demo?
    @State private var openedMessage: Message?
    /// 重なったピンなど、押した場所に選べるものが複数あるとき
    @State private var choices: Choices?
    @State private var choosing = false
    @State private var composing = false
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
                    cells: showHeatmap ? model.heatmap : [], messages: pins, demos: model.today,
                    joinedIDs: model.activeIDs, here: model.here, appearance: settings.appearance,
                    onRegion: showMessages, onDemo: { openedDemo = $0 }, onMessages: open
                )
                .ignoresSafeArea()
            } else {
                EmptyNotice(title: "地図を表示できません", symbol: "map", text: "Google Maps の API キーが設定されていません。")
            }
        }
        .onValueChange(of: model.demos) { _ in
            if let region { showMessages(in: region) }
        }
        .safeAreaInset(edge: .top) {
            HStack {
                toggleButton("ヒートマップ", isOn: $showHeatmap, symbol: showHeatmap ? "person.fill" : "person", color: .blue)
                toggleButton("施設名", isOn: settings.$shops, symbol: settings.shops ? "building.2.fill" : "building.2", color: .blue)
                if model.current != nil {
                    // 集計は 5 分ごとなので、最初の集計までは人数を出さない
                    Text(model.snapshot.map { $0.total > 0 ? "総参加人数：\($0.total.formatted())人" : "総参加人数：集計中" } ?? "総参加人数：集計中")
                        .font(.headline)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .padding(8)
                        .background(.thinMaterial, in: Capsule())
                }
                Spacer()
            }
            .padding(.leading, 12)
            // 右上の方位磁針のボタンに重ねない
            .padding(.trailing, 72)
        }
        .confirmationDialog("どれを開きますか？", isPresented: $choosing, titleVisibility: .visible, presenting: choices) { choices in
            ForEach(choices.messages) { message in
                Button(message.text.replacingOccurrences(of: "\n", with: " ")) { openedMessage = message }
            }
            if choices.canPost { Button("ここに投稿する") { composing = true } }
        }
        .sheet(isPresented: $composing) { ComposeView().sheetContent() }
        .sheet(item: $openedDemo) { DemoDetail(demo: $0).sheetContent() }
        .sheet(item: $openedMessage) { MessageDetail(message: $0).sheetContent() }
        .task {
            // 位置の送信は 5 分ごとの更新に任せる。自分の位置を押したかの判定には、今の位置を使う
            await model.updateLocation()
            await model.loadMessages(unlessRecent: true)
        }
    }

    /// 地図の左上の、表示を切り替える丸いボタン
    private func toggleButton(_ label: String, isOn: Binding<Bool>, symbol: String, color: Color) -> some View {
        Button { isOn.wrappedValue.toggle() } label: {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(isOn.wrappedValue ? color : .gray)
                .frame(width: 44, height: 44)
                .background(.regularMaterial, in: Circle())
        }
        .accessibilityLabel(label)
        .accessibilityValue(isOn.wrappedValue ? "表示" : "非表示")
    }

    /// 押した場所にメッセージがあれば開く。自分の位置なら投稿できる
    private func open(_ messages: [Message], mine: Bool) {
        let canPost = mine && model.current != nil
        if messages.isEmpty {
            compose()
        } else if messages.count == 1, !canPost {
            openedMessage = messages[0]
        } else {
            choices = Choices(messages: messages, canPost: canPost)
            choosing = true
        }
    }

    /// 自分の位置を押したら投稿する。投稿できるのは参加中だけ
    private func compose() {
        if model.current == nil {
            model.errorMessage = "デモに参加すると投稿できます。"
        } else {
            composing = true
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

private struct Choices {
    var messages: [Message]
    var canPost: Bool
}

extension Point {
    var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: latitude, longitude: longitude) }
}
