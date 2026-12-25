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

    /// ピンは投稿から 60 分で消す
    private var pins: [Message] {
        model.messages.filter { $0.postedAt > Date.now.addingTimeInterval(-3600) }
    }

    var body: some View {
        Map(position: $camera) {
            UserAnnotation()
            ForEach(model.today) { demo in
                MapCircle(center: demo.startPoint.coordinate, radius: demo.radiusMeters)
                    .foregroundStyle(.purple.opacity(0.08))
                    .stroke(.purple, lineWidth: 1)
                Annotation(demo.title, coordinate: demo.startPoint.coordinate, anchor: .bottom) {
                    Button { openedDemo = demo } label: {
                        pin("megaphone.fill", color: .purple)
                    }
                    .accessibilityLabel("デモ: \(demo.title)")
                    .accessibilityIdentifier("demoPin")
                }
            }
            ForEach(model.snapshot?.cells ?? [], id: \.self) { cell in
                MapPolygon(coordinates: cell.center.square(side: 50))
                    .foregroundStyle(.orange.opacity(min(0.3 + Double(cell.count) * 0.08, 0.85)))
            }
            ForEach(pins) { message in
                Annotation("", coordinate: message.position.coordinate, anchor: .bottom) {
                    Button { openedMessage = message } label: {
                        pin(message.category == .urgent ? "exclamationmark" : "info", color: message.category.color)
                    }
                    .accessibilityLabel("\(message.category.label): \(message.body)")
                }
            }
        }
        .mapControls { MapUserLocationButton() }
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
        .sheet(isPresented: $showingSettings) { SettingsView().sheetContent() }
        .task {
            await model.sendPing()
            await model.loadMessages()
        }
    }

    private func pin(_ symbol: String, color: Color) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 15, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 34, height: 34)
            .background(color, in: Circle())
            .overlay(Circle().stroke(.white, lineWidth: 2))
            .shadow(radius: 2)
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
