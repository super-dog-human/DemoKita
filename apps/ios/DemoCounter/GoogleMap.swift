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
    var onMyLocation: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> GMSMapView {
        let options = GMSMapViewOptions()
        // 現在地が分かるまでは日本全体を表示する
        options.camera = GMSCameraPosition(latitude: 36, longitude: 138, zoom: 5)
        let map = GMSMapView(options: options)
        map.delegate = context.coordinator
        map.isMyLocationEnabled = true
        map.settings.myLocationButton = true
        // 地図は平面で見せる。建物の立体表示と、傾ける操作を止める
        map.isBuildingsEnabled = false
        map.settings.tiltGestures = false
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
        coordinator.messageMarkers = []
        coordinator.demoMarkers = []

        if !cells.isEmpty {
            HeatmapLayer(cells: cells).map = map
        }
        for message in messages {
            let marker = GMSMarker(position: message.position.coordinate)
            marker.icon = PinImage.message(message.category)
            marker.title = "\(message.category.label): \(message.text)"
            marker.userData = message.id
            marker.zIndex = 1
            marker.map = map
            coordinator.messageMarkers.append(marker)
        }
        // デモのピンは手前に置いて、メッセージに隠れないようにする
        coordinator.demoMarkers = demos.map { demo in
            let marker = GMSMarker(position: demo.startPoint.coordinate)
            marker.title = "\(joinedIDs.contains(demo.id) ? "参加中の" : "")デモ: \(demo.title)"
            marker.userData = demo.id
            marker.zIndex = 2
            marker.map = map
            return marker
        }
        coordinator.styleDemos(on: map)
        coordinator.spreadMessages(on: map)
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
        var messageMarkers: [GMSMarker] = []
        var demoMarkers: [GMSMarker] = []
        /// 広い範囲を表示しているときは、デモのピンを小さくして、ヒートマップが見えるようにする
        private var compact = false

        /// 縮尺に合わせて、デモのピンの絵を選ぶ
        func styleDemos(on map: GMSMapView) {
            // 起動直後の縮尺（15）より引いたら小さくする
            compact = map.camera.zoom < 14.9
            for marker in demoMarkers {
                guard let demo = parent.demos.first(where: { $0.id == marker.userData as? String }) else { continue }
                let joined = parent.joinedIDs.contains(demo.id)
                if compact {
                    // 開始地点の真上に置いて、地点そのものは隠さない
                    marker.icon = PinImage.smallDemo(joined: joined)
                    marker.groundAnchor = CGPoint(x: 0.5, y: 1)
                } else {
                    let icon = PinImage.demo(title: demo.title, joined: joined)
                    marker.icon = icon
                    marker.groundAnchor = CGPoint(x: 0.5, y: PinImage.anchorHeight / icon.size.height)
                }
            }
        }

        init(_ parent: GoogleMap) { self.parent = parent }

        /// メッセージのピンが、デモのピンやほかのメッセージに重なるときは、画面上で横にずらす。
        /// 地図上の位置は変えず、アイコンの置き方だけを変える
        func spreadMessages(on map: GMSMapView) {
            // デモのピン（広域では小さな四角、それ以外は四角と名前）が占める範囲
            let demoAreas = parent.demos.map { demo in
                let point = map.projection.point(for: demo.startPoint.coordinate)
                return compact
                    ? CGRect(x: point.x - 16, y: point.y - 32, width: 32, height: 32)
                    : CGRect(x: point.x - 34, y: point.y - PinImage.anchorHeight, width: 68, height: PinImage.anchorHeight + 22)
            }
            // 自分の位置は押して投稿するので、ピンで隠さない
            var placed: [CGPoint] = parent.here.map { [map.projection.point(for: $0.coordinate)] } ?? []
            func isFree(_ p: CGPoint) -> Bool {
                !demoAreas.contains { $0.insetBy(dx: -15, dy: -15).contains(p) }
                    && !placed.contains { hypot($0.x - p.x, $0.y - p.y) < 30 }
            }
            for marker in messageMarkers {
                let origin = map.projection.point(for: marker.position)
                // 近い順に、空いている場所を探す
                let candidates = [origin] + stride(from: 16.0, through: 160, by: 16).flatMap { radius in
                    (0..<12).map { step in
                        let angle = Double(step) * .pi / 6
                        return CGPoint(x: origin.x + radius * cos(angle), y: origin.y + radius * sin(angle))
                    }
                }
                let spot = candidates.first(where: isFree) ?? origin
                placed.append(spot)
                let size = marker.icon?.size ?? CGSize(width: 38, height: 38)
                marker.groundAnchor = CGPoint(x: 0.5 - (spot.x - origin.x) / size.width,
                                              y: 0.5 - (spot.y - origin.y) / size.height)
            }
        }

        func mapView(_ mapView: GMSMapView, idleAt position: GMSCameraPosition) {
            // 縮尺や向きが変わると重なり方も変わる
            styleDemos(on: mapView)
            spreadMessages(on: mapView)
            let bounds = GMSCoordinateBounds(region: mapView.projection.visibleRegion())
            parent.onRegion(MapRegion(
                center: Point(latitude: position.target.latitude, longitude: position.target.longitude),
                latitudeSpan: bounds.northEast.latitude - bounds.southWest.latitude,
                longitudeSpan: bounds.northEast.longitude - bounds.southWest.longitude
            ))
        }

        func mapView(_ mapView: GMSMapView, didTapMyLocation location: CLLocationCoordinate2D) {
            parent.onMyLocation()
        }

        /// 青い点は小さいので、すぐ近くを押した場合も自分の位置とみなす
        func mapView(_ mapView: GMSMapView, didTapAt coordinate: CLLocationCoordinate2D) {
            guard let here = parent.here else { return }
            let mine = mapView.projection.point(for: here.coordinate)
            let tapped = mapView.projection.point(for: coordinate)
            if hypot(mine.x - tapped.x, mine.y - tapped.y) < 30 { parent.onMyLocation() }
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

/// ピンの絵。iOS 15 でも描けるように、UIKit で描く
enum PinImage {
    /// デモの位置を合わせる、四角の下端の高さ
    static let anchorHeight: CGFloat = 52

    /// デモは大きな角丸の四角と名前。参加中は緑、参加していなければ灰色
    static func demo(title: String, joined: Bool) -> UIImage {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingTail
        let font = UIFont.systemFont(ofSize: UIFont.preferredFont(forTextStyle: .caption1).pointSize, weight: .bold)
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: UIColor.black, .paragraphStyle: paragraph]
        let textWidth = min(ceil((title as NSString).size(withAttributes: attributes).width), 172)
        let size = CGSize(width: max(52, textWidth + 8), height: anchorHeight + 2 + ceil(font.lineHeight))
        return UIGraphicsImageRenderer(size: size).image { _ in
            let square = CGRect(x: (size.width - 48) / 2, y: 2, width: 48, height: 48)
            let shape = UIBezierPath(roundedRect: square, cornerRadius: 12)
            (joined ? UIColor.systemGreen : .systemGray).setFill()
            shape.fill()
            UIColor.white.setStroke()
            shape.lineWidth = 3
            shape.stroke()
            draw("megaphone.fill", size: 22, at: square)
            let label = CGRect(x: (size.width - textWidth - 8) / 2, y: anchorHeight + 2, width: textWidth + 8, height: ceil(font.lineHeight))
            UIColor.white.withAlphaComponent(0.85).setFill()
            UIBezierPath(roundedRect: label, cornerRadius: label.height / 2).fill()
            (title as NSString).draw(in: label.insetBy(dx: 4, dy: 0), withAttributes: attributes)
        }
    }

    /// 広い範囲を表示しているときのデモのピン。名前はなく、少し透かす
    static func smallDemo(joined: Bool) -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 32, height: 32)).image { _ in
            let square = CGRect(x: 4, y: 4, width: 24, height: 24)
            let shape = UIBezierPath(roundedRect: square, cornerRadius: 7)
            (joined ? UIColor.systemGreen : .systemGray).withAlphaComponent(0.8).setFill()
            shape.fill()
            UIColor.white.setStroke()
            shape.lineWidth = 1.5
            shape.stroke()
            draw("megaphone.fill", size: 11, at: square)
        }
    }

    /// メッセージは小さな丸。見た目より広く押せるように、余白を付ける
    static func message(_ category: MessageCategory) -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 38, height: 38)).image { _ in
            let circle = CGRect(x: 6, y: 6, width: 26, height: 26)
            let shape = UIBezierPath(ovalIn: circle)
            UIColor(category.color).setFill()
            shape.fill()
            UIColor.white.setStroke()
            shape.lineWidth = 1.5
            shape.stroke()
            draw(category == .urgent ? "exclamationmark" : "info", size: 12, at: circle)
        }
    }

    private static func draw(_ name: String, size: CGFloat, at area: CGRect) {
        let configuration = UIImage.SymbolConfiguration(pointSize: size, weight: .bold)
        guard let symbol = UIImage(systemName: name, withConfiguration: configuration)?
            .withTintColor(.white, renderingMode: .alwaysOriginal) else { return }
        symbol.draw(at: CGPoint(x: area.midX - symbol.size.width / 2, y: area.midY - symbol.size.height / 2))
    }
}
