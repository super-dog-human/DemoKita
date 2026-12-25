import DemoCounterKit
import CoreLocation
import SwiftUI

struct MapTab: View {
    @Environment(AppModel.self) private var model
    @State private var openedDemo: Demo?
    @State private var openedMessage: Message?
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
                    cells: showHeatmap ? model.snapshot?.cells ?? [] : [], messages: pins, demos: model.today,
                    joinedIDs: Set(model.history.map(\.demoId)), here: model.here, appearance: settings.appearance,
                    onRegion: showMessages, onDemo: { openedDemo = $0 }, onMessage: { openedMessage = $0 },
                    onMyLocation: compose
                )
                .ignoresSafeArea()
            } else {
                ContentUnavailableView("地図を表示できません", systemImage: "map", description: Text("Google Maps の API キーが設定されていません。"))
            }
        }
        .onChange(of: model.demos) {
            if let region { showMessages(in: region) }
        }
        .safeAreaInset(edge: .top) {
            HStack {
                if let demo = model.current {
                    // ヒートマップは参加中だけ出るので、切り替えも参加中だけ
                    Button { showHeatmap.toggle() } label: {
                        Image(systemName: showHeatmap ? "flame.fill" : "flame")
                            .font(.title3)
                            .foregroundStyle(showHeatmap ? .orange : .gray)
                            .frame(width: 44, height: 44)
                            .background(.regularMaterial, in: Circle())
                    }
                    .accessibilityLabel("ヒートマップ")
                    .accessibilityValue(showHeatmap ? "表示" : "非表示")
                    Text("参加中: \(demo.title)")
                        .font(.headline)
                        .lineLimit(1)
                        .padding(8)
                        .background(.thinMaterial, in: Capsule())
                }
                Spacer()
            }
            .padding(.leading, 12)
            // 右上の方位磁針のボタンに重ねない
            .padding(.trailing, 72)
        }
        .sheet(isPresented: $composing) { ComposeView().sheetContent() }
        .sheet(item: $openedDemo) { DemoDetail(demo: $0).sheetContent() }
        .sheet(item: $openedMessage) { MessageDetail(message: $0).sheetContent() }
        .task {
            await model.sendPing()
            await model.loadMessages()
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
