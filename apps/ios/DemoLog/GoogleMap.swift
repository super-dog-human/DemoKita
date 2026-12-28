import DemoLogKit
import GoogleMaps
import SwiftUI

/// 画面に出ている範囲
struct MapRegion: Equatable {
    var center: Point
    var latitudeSpan: Double
    var longitudeSpan: Double
}

/// 地図を動かす先。同じ場所をもう一度選んでも動くように、指示ごとに ID を持つ
struct MapFocus {
    let id = UUID()
    let point: Point
}

/// Google Maps の地図。ピンとヒートマップを重ねる
struct GoogleMap: UIViewRepresentable {
    /// API キーがないと地図を作れない。起動後の最初の利用で SDK に渡す
    @MainActor static let available: Bool = {
        guard let key = Bundle.main.infoDictionary?["GoogleMapsAPIKey"] as? String, !key.isEmpty else { return false }
        return GMSServices.provideAPIKey(key)
    }()

    var cells: [Cell]
    var showHeatmap: Bool
    var messages: [Message]
    var demos: [Demo]
    /// 参加しているデモ。ピンの見た目を変える
    var joinedIDs: Set<String>
    var here: Point?
    var focus: MapFocus?
    var appearance: MapAppearance
    var onRegion: (MapRegion) -> Void
    var onDemo: (Demo) -> Void
    /// 地図を押した位置にあるメッセージ
    var onMessages: ([Message]) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> GMSMapView {
        let options = GMSMapViewOptions()
        // 現在地が分かるまでは日本全体を表示する
        options.camera = GMSCameraPosition(latitude: 36, longitude: 138, zoom: 5)
        let map = GMSMapView(options: options)
        map.delegate = context.coordinator
        map.isMyLocationEnabled = true
        map.settings.myLocationButton = true
        // 地図を回したときに右上に出る。押すと北が上に戻る
        map.settings.compassButton = true
        // 地図は平面で見せる。建物の立体表示と、傾ける操作を止める
        map.isBuildingsEnabled = false
        map.settings.tiltGestures = false
        map.accessibilityElementsHidden = false
        return map
    }

    /// 投稿の吹き出しを、本来の位置からずらして描く量（画面上の点）。デモの開始地点から 50m 以内のときだけ
    static func shift(for message: Message, demos: [Demo]) -> CGPoint {
        demos.contains { $0.distance(to: message.position) <= 50 } ? CGPoint(x: -27, y: -12) : .zero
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

        if let focus, focus.id != coordinator.focused {
            coordinator.focused = focus.id
            coordinator.centered = true
            // 下半分に詳細が開くので、デモが画面の上から 4 分の 1 に来るように、中心を南へずらす
            let zoom: Float = 16
            let latitude = focus.point.latitude
            let metersPerPoint = 156_543.03 * cos(latitude * .pi / 180) / pow(2, Double(zoom))
            let shift = Double(map.bounds.height) / 4 * metersPerPoint / 111_320
            map.animate(to: GMSCameraPosition(latitude: latitude - shift, longitude: focus.point.longitude, zoom: zoom))
        }

        // ヒートマップは分布が変わったときだけ作り直す。表示の切り替えは透明度だけで行い、すぐに反応させる
        if cells != coordinator.cells {
            coordinator.cells = cells
            coordinator.heatmap?.map = nil
            coordinator.heatmap = cells.isEmpty ? nil : HeatmapLayer(cells: cells, screenScale: Double(UIScreen.main.scale))
            coordinator.heatmap?.opacity = showHeatmap ? 1 : 0
            coordinator.heatmap?.map = map
        }
        coordinator.heatmap?.opacity = showHeatmap ? 1 : 0

        let drawn = Drawn(messages: messages.map(\.id), demos: demos.map(\.id), joined: joinedIDs, language: AppLanguage.current)
        guard drawn != coordinator.drawn else { return }
        coordinator.drawn = drawn
        for marker in coordinator.messageMarkers + coordinator.demoMarkers { marker.map = nil }
        coordinator.messageMarkers = messages.map { message in
            let marker = GMSMarker(position: message.position.coordinate)
            marker.icon = PinImage.message(message.category)
            marker.title = "\(message.category.label): \(message.text)"
            marker.userData = message.id
            // デモのピンの下に隠れる投稿（開始地点の近く）は、ピンの左上の角にずらして手前に描く
            let shift = Self.shift(for: message, demos: demos)
            marker.groundAnchor = CGPoint(
                x: PinImage.messageAnchor.x - shift.x / marker.icon!.size.width,
                y: PinImage.messageAnchor.y - shift.y / marker.icon!.size.height
            )
            marker.zIndex = shift == .zero ? 2 : 4
            marker.map = map
            return marker
        }
        coordinator.demoMarkers = demos.map { demo in
            let marker = GMSMarker(position: demo.startPoint.coordinate)
            marker.title = tr(joinedIDs.contains(demo.id) ? "参加中のデモ: %@" : "デモ: %@", demo.title)
            marker.userData = demo.id
            // デモのピンは、重ならないメッセージより手前に置く
            marker.zIndex = 3
            marker.map = map
            return marker
        }
        coordinator.styleDemos(on: map)
    }

    struct Drawn: Equatable {
        var messages: [String]
        var demos: [String]
        var joined: Set<String>
        var language: String
    }

    @MainActor final class Coordinator: NSObject, @preconcurrency GMSMapViewDelegate {
        var parent: GoogleMap
        var drawn: Drawn?
        var appearance: MapAppearance?
        var centered = false
        var focused: UUID?
        var demoMarkers: [GMSMarker] = []
        var messageMarkers: [GMSMarker] = []
        var cells: [Cell] = []
        var heatmap: HeatmapLayer?
        /// 縮尺に合わせて、デモ名の有無を切り替える。ピンの大きさは変えない
        func styleDemos(on map: GMSMapView) {
            // 起動直後の縮尺（15）から、およそ 2 倍より広く引いたら名前を消す
            let titled = map.camera.zoom >= 14
            for marker in demoMarkers {
                guard let demo = parent.demos.first(where: { $0.id == marker.userData as? String }) else { continue }
                let icon = PinImage.demo(title: titled ? demo.title : nil, joined: parent.joinedIDs.contains(demo.id))
                marker.icon = icon
                marker.groundAnchor = CGPoint(x: 0.5, y: PinImage.anchorHeight / icon.size.height)
            }
        }

        init(_ parent: GoogleMap) { self.parent = parent }

        func mapView(_ mapView: GMSMapView, idleAt position: GMSCameraPosition) {
            styleDemos(on: mapView)
            let bounds = GMSCoordinateBounds(region: mapView.projection.visibleRegion())
            parent.onRegion(MapRegion(
                center: Point(latitude: position.target.latitude, longitude: position.target.longitude),
                latitudeSpan: bounds.northEast.latitude - bounds.southWest.latitude,
                longitudeSpan: bounds.northEast.longitude - bounds.southWest.longitude
            ))
        }

        /// 吹き出しの中ほどの、画面上の位置
        private func bubble(_ message: Message, on map: GMSMapView) -> CGPoint {
            let p = map.projection.point(for: message.position.coordinate)
            let shift = GoogleMap.shift(for: message, demos: parent.demos)
            return CGPoint(x: p.x + PinImage.messageCenter.x + shift.x, y: p.y + PinImage.messageCenter.y + shift.y)
        }

        /// 押した位置の近くにあるメッセージを集める。重なったピンはまとめて渡して選んでもらう
        private func tapped(_ point: CGPoint, on map: GMSMapView) {
            let messages = parent.messages.filter {
                let p = bubble($0, on: map)
                return hypot(p.x - point.x, p.y - point.y) < 22
            }
            if !messages.isEmpty { parent.onMessages(messages) }
        }

        func mapView(_ mapView: GMSMapView, didTapMyLocation location: CLLocationCoordinate2D) {
            tapped(mapView.projection.point(for: location), on: mapView)
        }

        func mapView(_ mapView: GMSMapView, didTapAt coordinate: CLLocationCoordinate2D) {
            tapped(mapView.projection.point(for: coordinate), on: mapView)
        }

        func mapView(_ mapView: GMSMapView, didTap marker: GMSMarker) -> Bool {
            if let demo = parent.demos.first(where: { $0.id == marker.userData as? String }) {
                parent.onDemo(demo)
            } else if let message = parent.messages.first(where: { $0.id == marker.userData as? String }) {
                // ピンが押されたときは、その吹き出しの位置で集める（ずらしたピンは、投稿の位置と離れている）
                tapped(bubble(message, on: mapView), on: mapView)
            }
            // 吹き出しは出さず、詳細の画面を開く
            return true
        }
    }
}

/// ピンの絵。iOS 15 でも描けるように、UIKit で描く
enum PinImage {
    /// デモの位置を合わせる、四角の下端の高さ
    static let anchorHeight: CGFloat = 46

    /// デモは角丸の四角で、緑。参加中は緑と白を反転して右上にチェックの印を付ける（印があるので、色に頼らず見分けられる）。名前があれば下に添える
    static func demo(title: String?, joined: Bool) -> UIImage {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingTail
        let font = UIFont.systemFont(ofSize: UIFont.preferredFont(forTextStyle: .caption1).pointSize, weight: .bold)
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: UIColor.black, .paragraphStyle: paragraph]
        let textWidth = title.map { min(ceil(($0 as NSString).size(withAttributes: attributes).width), 172) } ?? 0
        let height = title == nil ? anchorHeight : anchorHeight + 2 + ceil(font.lineHeight)
        let size = CGSize(width: max(52, textWidth + 8), height: height)
        return UIGraphicsImageRenderer(size: size).image { _ in
            let square = CGRect(x: (size.width - 38) / 2, y: 6, width: 38, height: 38)
            let shape = UIBezierPath(roundedRect: square, cornerRadius: 10)
            (joined ? UIColor.white : .systemGreen).setFill()
            shape.fill()
            (joined ? UIColor.systemGreen : .white).setStroke()
            shape.lineWidth = joined ? 4 : 2.5
            shape.stroke()
            draw("megaphone.fill", size: 17, at: square, color: joined ? .systemGreen : .white)
            if joined {
                let badge = CGRect(x: square.maxX - 12, y: square.minY - 5, width: 19, height: 19)
                let circle = UIBezierPath(ovalIn: badge)
                UIColor.systemGreen.setFill()
                circle.fill()
                UIColor.white.setStroke()
                circle.lineWidth = 2
                circle.stroke()
                draw("checkmark", size: 10, at: badge)
            }
            guard let title else { return }
            let label = CGRect(x: (size.width - textWidth - 8) / 2, y: anchorHeight + 2, width: textWidth + 8, height: ceil(font.lineHeight))
            UIColor.white.withAlphaComponent(0.85).setFill()
            UIBezierPath(roundedRect: label, cornerRadius: label.height / 2).fill()
            (title as NSString).draw(in: label.insetBy(dx: 4, dy: 0), withAttributes: attributes)
        }
    }

    /// メッセージの吹き出しで、投稿の位置に合わせる点（左下のしっぽの先）
    static let messageAnchor = CGPoint(x: 0.36, y: 0.79)
    /// 投稿の位置から見た、吹き出しの中ほど。押した位置の判定に使う
    static let messageCenter = CGPoint(x: 5, y: -10)

    /// メッセージは色を塗った吹き出しを、白で縁取る。見た目より広く押せるように、余白を付ける
    static func message(_ category: MessageCategory) -> UIImage {
        let configuration = UIImage.SymbolConfiguration(pointSize: 18, weight: .regular)
        let symbol = UIImage(systemName: "bubble.left.fill", withConfiguration: configuration)!
        let size = CGSize(width: 32, height: 32)
        return UIGraphicsImageRenderer(size: size).image { _ in
            let origin = CGPoint(x: (size.width - symbol.size.width) / 2, y: (size.height - symbol.size.height) / 2)
            // 白い形を少しずつずらして重ね、縁取りにする
            let white = symbol.withTintColor(.white, renderingMode: .alwaysOriginal)
            for step in 0..<16 {
                let angle = CGFloat(step) * .pi / 8
                white.draw(at: CGPoint(x: origin.x + 2.5 * cos(angle), y: origin.y + 2.5 * sin(angle)))
            }
            symbol.withTintColor(UIColor(category.color), renderingMode: .alwaysOriginal).draw(at: origin)
        }
    }

    private static func draw(_ name: String, size: CGFloat, at area: CGRect, color: UIColor = .white) {
        let configuration = UIImage.SymbolConfiguration(pointSize: size, weight: .bold)
        guard let symbol = UIImage(systemName: name, withConfiguration: configuration)?
            .withTintColor(color, renderingMode: .alwaysOriginal) else { return }
        symbol.draw(at: CGPoint(x: area.midX - symbol.size.width / 2, y: area.midY - symbol.size.height / 2))
    }
}
