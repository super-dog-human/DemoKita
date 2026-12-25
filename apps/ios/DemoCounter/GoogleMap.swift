import DemoCounterKit
import GoogleMaps
import SwiftUI

/// 画面に出ている範囲
struct MapRegion: Equatable {
    var center: Point
    var latitudeSpan: Double
    var longitudeSpan: Double
}

/// Google Maps の地図。ピンとヒートマップを重ねる
struct GoogleMap: UIViewRepresentable {
    /// API キーがないと地図を作れない。起動後の最初の利用で SDK に渡す
    @MainActor static let available: Bool = {
        guard let key = Bundle.main.infoDictionary?["GoogleMapsAPIKey"] as? String, !key.isEmpty else { return false }
        return GMSServices.provideAPIKey(key)
    }()

    var cells: [Cell]
    var messages: [Message]
    var demos: [Demo]
    /// 参加しているデモ。ピンの見た目を変える
    var joinedIDs: Set<String>
    var here: Point?
    var appearance: MapAppearance
    var onRegion: (MapRegion) -> Void
    var onDemo: (Demo) -> Void
    var onMessage: (Message) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> GMSMapView {
        let options = GMSMapViewOptions()
        // 現在地が分かるまでは日本全体を表示する
        options.camera = GMSCameraPosition(latitude: 36, longitude: 138, zoom: 5)
        let map = GMSMapView(options: options)
        map.delegate = context.coordinator
        map.isMyLocationEnabled = true
        map.settings.myLocationButton = true
        map.accessibilityElementsHidden = false
        return map
    }

    func updateUIView(_ map: GMSMapView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self

        if appearance != coordinator.appearance {
            coordinator.appearance = appearance
            appearance.apply(to: map)
        }

        // 最初に現在地が分かったときだけ、周辺を表示する。以後は利用者の操作を優先する
        if !coordinator.centered, let here {
            coordinator.centered = true
            map.camera = GMSCameraPosition(target: here.coordinate, zoom: 15)
        }

        let drawn = Drawn(cells: cells, messages: messages.map(\.id), demos: demos.map(\.id), joined: joinedIDs)
        guard drawn != coordinator.drawn else { return }
        coordinator.drawn = drawn
        map.clear()

        // ヒートマップ。1 人でも見えるように、縮尺に関係なく一定の大きさの丸にし、人数が多いほど大きくする
        for cell in cells {
            let marker = GMSMarker(position: cell.center.coordinate)
            marker.icon = ImageRenderer.pin(HeatDot(count: cell.count))
            marker.groundAnchor = CGPoint(x: 0.5, y: 0.5)
            marker.isTappable = false
            marker.zIndex = 0
            marker.map = map
        }
        for message in messages {
            let marker = GMSMarker(position: message.position.coordinate)
            marker.icon = ImageRenderer.pin(MessagePin(category: message.category))
            marker.title = "\(message.category.label): \(message.text)"
            marker.userData = message.id
            marker.zIndex = 1
            marker.map = map
        }
        // デモのピンは手前に置いて、メッセージに隠れないようにする
        for demo in demos {
            let marker = GMSMarker(position: demo.startPoint.coordinate)
            marker.icon = ImageRenderer.pin(DemoPin(title: demo.title, joined: joinedIDs.contains(demo.id)))
            marker.groundAnchor = CGPoint(x: 0.5, y: DemoPin.anchorHeight / (marker.icon?.size.height ?? DemoPin.anchorHeight))
            marker.title = "\(joinedIDs.contains(demo.id) ? "参加中の" : "")デモ: \(demo.title)"
            marker.userData = demo.id
            marker.zIndex = 2
            marker.map = map
        }
    }

    struct Drawn: Equatable {
        var cells: [Cell]
        var messages: [String]
        var demos: [String]
        var joined: Set<String>
    }

    @MainActor final class Coordinator: NSObject, @preconcurrency GMSMapViewDelegate {
        var parent: GoogleMap
        var drawn: Drawn?
        var appearance: MapAppearance?
        var centered = false

        init(_ parent: GoogleMap) { self.parent = parent }

        func mapView(_ mapView: GMSMapView, idleAt position: GMSCameraPosition) {
            let bounds = GMSCoordinateBounds(region: mapView.projection.visibleRegion())
            parent.onRegion(MapRegion(
                center: Point(latitude: position.target.latitude, longitude: position.target.longitude),
                latitudeSpan: bounds.northEast.latitude - bounds.southWest.latitude,
                longitudeSpan: bounds.northEast.longitude - bounds.southWest.longitude
            ))
        }

        func mapView(_ mapView: GMSMapView, didTap marker: GMSMarker) -> Bool {
            let id = marker.userData as? String
            if let demo = parent.demos.first(where: { $0.id == id }) {
                parent.onDemo(demo)
            } else if let message = parent.messages.first(where: { $0.id == id }) {
                parent.onMessage(message)
            }
            // 吹き出しは出さず、詳細の画面を開く
            return true
        }
    }
}

extension ImageRenderer where Content == AnyView {
    @MainActor static func pin(_ view: some View) -> UIImage? {
        let renderer = ImageRenderer(content: AnyView(view))
        renderer.scale = UITraitCollection.current.displayScale
        return renderer.uiImage
    }
}

private struct HeatDot: View {
    var count: Int

    var body: some View {
        // 1 人でも、現在地の青い点より大きくする
        let size = min(30 + 8 * log2(Double(max(count, 1))), 72)
        Circle()
            .fill(.orange.opacity(min(0.4 + Double(count) * 0.04, 0.75)))
            .overlay(Circle().stroke(.orange, lineWidth: 1.5))
            .frame(width: size, height: size)
            .padding(1)
    }
}

/// デモは大きな角丸の四角。参加中は緑のチェックにする
private struct DemoPin: View {
    static let anchorHeight: CGFloat = 52
    var title: String
    var joined: Bool

    var body: some View {
        VStack(spacing: 2) {
            Image(systemName: joined ? "checkmark" : "megaphone.fill")
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 48, height: 48)
                .background(joined ? Color.green : .purple, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(.white, lineWidth: 3))
                .padding(2)
            Text(title)
                .font(.caption.bold())
                .foregroundStyle(.black)
                .lineLimit(1)
                .padding(.horizontal, 4)
                .background(.white.opacity(0.85), in: Capsule())
                .frame(maxWidth: 180)
        }
    }
}

/// メッセージは小さな丸
private struct MessagePin: View {
    var category: MessageCategory

    var body: some View {
        Image(systemName: category == .urgent ? "exclamationmark" : "info")
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 26, height: 26)
            .background(category.color, in: Circle())
            .overlay(Circle().stroke(.white, lineWidth: 1.5))
            // 見た目より広く押せるようにする
            .padding(6)
    }
}
