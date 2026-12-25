import DemoCounterKit
import CoreLocation
import SwiftUI

struct MapTab: View {
    @Environment(AppModel.self) private var model
    @State private var openedDemo: Demo?
    @State private var openedMessage: Message?
    @State private var showingSettings = false
    /// 広い範囲を表示しているときは、メッセージのピンを出さない
    @State private var zoomedIn = false
    @State private var region: MapRegion?
    private var settings = MapSettings()

    /// ピンは投稿から 60 分で消す
    private var pins: [Message] {
        zoomedIn ? model.messages.filter { $0.postedAt > Date.now.addingTimeInterval(-3600) } : []
    }

    var body: some View {
        Group {
            if GoogleMap.available {
                GoogleMap(
                    cells: model.snapshot?.cells ?? [], messages: pins, demos: model.today,
                    joinedIDs: Set(model.history.map(\.demoId)), here: model.here, appearance: settings.appearance,
                    onRegion: showMessages, onDemo: { openedDemo = $0 }, onMessage: { openedMessage = $0 }
                )
                .ignoresSafeArea(edges: .top)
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
                    Text("参加中: \(demo.title)")
                        .font(.headline)
                        .padding(8)
                        .background(.thinMaterial, in: Capsule())
                }
                Spacer()
                Button { showingSettings = true } label: {
                    Image(systemName: "gearshape.fill").padding(10).background(.thinMaterial, in: Circle())
                }
                .accessibilityLabel("設定")
            }
            .padding(.horizontal)
        }
        .sheet(item: $openedDemo) { DemoDetail(demo: $0).sheetContent() }
        .sheet(item: $openedMessage) { MessageDetail(message: $0).sheetContent() }
        .sheet(isPresented: $showingSettings) { SettingsView().presentationDragIndicator(.visible).sheetContent() }
        .task {
            await model.sendPing()
            await model.loadMessages()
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

    /// この点を中心にした正方形の頂点
    func square(side: Double) -> [CLLocationCoordinate2D] {
        let lat = side / 2 / 111_195
        let lng = lat / cos(latitude * .pi / 180)
        return [(-1.0, -1.0), (-1, 1), (1, 1), (1, -1)].map {
            CLLocationCoordinate2D(latitude: latitude + $0.0 * lat, longitude: longitude + $0.1 * lng)
        }
    }
}
