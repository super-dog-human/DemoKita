import DemoCounterKit
import MapKit
import SwiftUI

struct MapTab: View {
    @Environment(AppModel.self) private var model
    @State private var camera: MapCameraPosition = .automatic
    @State private var selected: Message?

    /// ピンは投稿から 60 分で消す
    private var pins: [Message] {
        model.messages.filter { $0.postedAt > Date.now.addingTimeInterval(-3600) }
    }

    var body: some View {
        Map(position: $camera) {
            UserAnnotation()
            ForEach(model.current.map { [$0] } ?? model.today) { demo in
                Marker(demo.title, coordinate: demo.startPoint.coordinate)
                MapCircle(center: demo.startPoint.coordinate, radius: demo.radiusMeters)
                    .foregroundStyle(.blue.opacity(0.08))
                    .stroke(.blue, lineWidth: 1)
            }
            ForEach(model.snapshot?.cells ?? [], id: \.self) { cell in
                MapPolygon(coordinates: cell.center.square(side: 50))
                    .foregroundStyle(.red.opacity(min(0.25 + Double(cell.count) * 0.08, 0.8)))
            }
            ForEach(pins) { message in
                Annotation("", coordinate: message.position.coordinate) {
                    Button { selected = message } label: {
                        Image(systemName: "bubble.left.fill").font(.title2).foregroundStyle(.orange)
                    }
                    .accessibilityLabel(message.body)
                }
            }
        }
        .mapControls { MapUserLocationButton() }
        .safeAreaInset(edge: .top) {
            if let demo = model.current {
                Text("参加中: \(demo.title)")
                    .font(.headline)
                    .padding(8)
                    .background(.thinMaterial, in: Capsule())
            }
        }
        .alert(selected?.body ?? "", isPresented: Binding(get: { selected != nil }, set: { if !$0 { selected = nil } })) {
            Button("閉じる", role: .cancel) {}
        }
        .task {
            await model.sendPing()
            await model.loadMessages()
        }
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
