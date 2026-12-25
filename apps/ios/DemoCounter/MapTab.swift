import DemoCounterKit
import MapKit
import SwiftUI

struct MapTab: View {
    @Environment(AppModel.self) private var model
    @State private var camera: MapCameraPosition = .automatic
    @State private var openedDemo: Demo?
    @State private var openedMessage: Message?
    @State private var showingSettings = false
    @State private var centered = false
    /// 広い範囲を表示しているときは、メッセージのピンを出さない
    @State private var zoomedIn = false
    @State private var region: MKCoordinateRegion?

    /// ピンは投稿から 60 分で消す
    private var pins: [Message] {
        zoomedIn ? model.messages.filter { $0.postedAt > Date.now.addingTimeInterval(-3600) } : []
    }

    var body: some View {
        Map(position: $camera) {
            UserAnnotation()
            ForEach(model.snapshot?.cells ?? [], id: \.self) { cell in
                MapPolygon(coordinates: cell.center.square(side: 50))
                    .foregroundStyle(.orange.opacity(min(0.3 + Double(cell.count) * 0.08, 0.85)))
            }
            ForEach(pins) { message in
                Annotation("", coordinate: message.position.coordinate, anchor: .bottom) {
                    Button { openedMessage = message } label: {
                        messagePin(message.category)
                    }
                    .accessibilityLabel("\(message.category.label): \(message.body)")
                }
            }
            // デモのピンは最後に描いて、メッセージに隠れないようにする
            ForEach(model.today) { demo in
                Annotation(demo.title, coordinate: demo.startPoint.coordinate, anchor: .bottom) {
                    Button { openedDemo = demo } label: { demoPin }
                        .accessibilityLabel("デモ: \(demo.title)")
                        .accessibilityIdentifier("demoPin")
                }
            }
        }
        .mapControls { MapUserLocationButton() }
        .onMapCameraChange(frequency: .onEnd) { context in
            showMessages(in: context.region)
        }
        .onChange(of: model.demos) {
            if let region { showMessages(in: region) }
        }
        // 最初に現在地が分かったときだけ、周辺を表示する。以後は利用者の操作を優先する
        .onChange(of: model.here, initial: true) { _, here in
            guard !centered, let here else { return }
            centered = true
            camera = .region(MKCoordinateRegion(center: here.coordinate, latitudinalMeters: 1500, longitudinalMeters: 1500))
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
    private func showMessages(in region: MKCoordinateRegion) {
        self.region = region
        zoomedIn = region.span.latitudeDelta < 0.045
        let visible = model.today.filter {
            zoomedIn && abs($0.startPoint.latitude - region.center.latitude) < region.span.latitudeDelta
                && abs($0.startPoint.longitude - region.center.longitude) < region.span.longitudeDelta
        }
        let ids = Set(visible.map(\.id))
        guard ids != model.visibleDemoIDs else { return }
        model.visibleDemoIDs = ids
        Task { await model.loadMessages() }
    }

    /// デモは大きな角丸の四角
    private var demoPin: some View {
        Image(systemName: "megaphone.fill")
            .font(.system(size: 22, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 48, height: 48)
            .background(.purple, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(.white, lineWidth: 3))
            .shadow(radius: 3)
    }

    /// メッセージは小さな丸
    private func messagePin(_ category: MessageCategory) -> some View {
        Image(systemName: category == .urgent ? "exclamationmark" : "info")
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 26, height: 26)
            .background(category.color, in: Circle())
            .overlay(Circle().stroke(.white, lineWidth: 1.5))
            .shadow(radius: 1)
            // 見た目より広く押せるようにする
            .padding(6)
            .contentShape(Circle())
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
