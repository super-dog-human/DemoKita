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
    /// 上に重ねる部品の高さ。方位磁針などを、その下に出す（ステータスバーの分は地図が自分で避ける）
    var topInset: CGFloat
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
        // 現在地に戻るボタンは、画面の側で描く
        // 地図を回したときに右上に出る。押すと北が上に戻る
        map.settings.compassButton = true
        // 右上の表示の切り替えのボタンに、方位磁針を重ねない
        map.padding = UIEdgeInsets(top: topInset, left: 0, bottom: 0, right: 0)
        // 地図は平面で見せる。建物の立体表示と、傾ける操作を止める
        map.isBuildingsEnabled = false
        map.settings.tiltGestures = false
        map.accessibilityElementsHidden = false
        // Google Maps のピンには押している間の見た目がないので、指が触れたことを自分で調べる。地図の操作は妨げない
        let press = UILongPressGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.press(_:)))
        press.minimumPressDuration = 0
        press.cancelsTouchesInView = false
        press.delaysTouchesEnded = false
        press.delegate = context.coordinator
        map.addGestureRecognizer(press)
        return map
    }

    /// 投稿のピンを、本来の位置からずらして描く量（画面上の点）。大きなデモのピンの 50m 以内のときだけ。
    /// 参加中のデモは小さな点なので、ずらさない
    static func shift(for message: Message, demos: [Demo], joined: Set<String>) -> CGPoint {
        demos.contains { !joined.contains($0.id) && $0.distance(to: message.position) <= 50 }
            ? CGPoint(x: -30, y: -8) : .zero
    }

    func updateUIView(_ map: GMSMapView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        if map.padding.top != topInset { map.padding.top = topInset }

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
            map.animate(to: GMSCameraPosition(target: focus.point.coordinate, zoom: 16))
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
            let shift = Self.shift(for: message, demos: demos, joined: joinedIDs)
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
            // デモのピンは、重ならないメッセージより手前に置く。参加中の小さな点は一番下
            marker.zIndex = joinedIDs.contains(demo.id) ? 1 : 3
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

    @MainActor final class Coordinator: NSObject, @preconcurrency GMSMapViewDelegate, UIGestureRecognizerDelegate {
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
                marker.groundAnchor = CGPoint(x: 0.5, y: PinImage.demoCenter / icon.size.height)
            }
        }

        init(_ parent: GoogleMap) { self.parent = parent }

        /// 指が触れている間の見た目を、元に戻す処理。触れているピンがなければ nil
        private var restore: (() -> Void)?
        private var pressStart = CGPoint.zero

        func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }

        /// 押している間は、ピンをわずかに大きくする
        @objc func press(_ gesture: UILongPressGestureRecognizer) {
            guard let map = gesture.view as? GMSMapView else { return }
            let point = gesture.location(in: map)
            switch gesture.state {
            case .began:
                release(after: 0)
                guard let marker = marker(at: point, on: map) else { return }
                pressStart = point
                restore = enlarge(marker, on: map)
            case .changed:
                // 指を動かしたら、地図を動かす操作なので戻す
                if hypot(point.x - pressStart.x, point.y - pressStart.y) > 10 { release(after: 0) }
            default:
                // すぐに指を離しても、変化が見えるようにする
                release(after: 0.15)
            }
        }

        /// ピンを大きくして、元に戻す処理を返す
        private func enlarge(_ marker: GMSMarker, on map: GMSMapView) -> () -> Void {
            // デモは、名前を変えず、丸だけを大きくした絵に差し替える
            if let demo = parent.demos.first(where: { $0.id == marker.userData as? String }) {
                let icon = marker.icon
                let title = map.camera.zoom >= 14 ? demo.title : nil
                marker.icon = PinImage.demo(title: title, joined: parent.joinedIDs.contains(demo.id), pressed: true)
                return { marker.icon = icon }
            }
            // 重なったメッセージは、押すとまとめて開くので、まとめて大きくする
            guard let top = parent.messages.first(where: { $0.id == marker.userData as? String }) else { return {} }
            let center = bubble(top, on: map)
            let restores = messageMarkers.compactMap { other -> (() -> Void)? in
                guard let message = parent.messages.first(where: { $0.id == other.userData as? String }),
                      let icon = other.icon else { return nil }
                let p = bubble(message, on: map)
                guard hypot(p.x - center.x, p.y - center.y) < 22 else { return nil }
                let anchor = other.groundAnchor
                let large = PinImage.message(message.category, pressed: true)
                // しっぽの先と、ずらした量は変えずに大きくする
                other.icon = large
                other.groundAnchor = CGPoint(
                    x: PinImage.messageAnchor.x + (anchor.x - PinImage.messageAnchor.x) * icon.size.width / large.size.width,
                    y: PinImage.messageAnchor.y + (anchor.y - PinImage.messageAnchor.y) * icon.size.height / large.size.height
                )
                return {
                    other.icon = icon
                    other.groundAnchor = anchor
                }
            }
            return { restores.forEach { $0() } }
        }

        private func release(after delay: TimeInterval) {
            guard let restore else { return }
            self.restore = nil
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: restore)
        }

        private func marker(at point: CGPoint, on map: GMSMapView) -> GMSMarker? {
            let hits = (demoMarkers + messageMarkers).filter { marker in
                if let message = parent.messages.first(where: { $0.id == marker.userData as? String }) {
                    let p = bubble(message, on: map)
                    return hypot(p.x - point.x, p.y - point.y) < 22
                }
                guard let size = marker.icon?.size else { return false }
                let p = map.projection.point(for: marker.position)
                let origin = CGPoint(x: p.x - size.width * marker.groundAnchor.x, y: p.y - size.height * marker.groundAnchor.y)
                return CGRect(origin: origin, size: size).contains(point)
            }
            // 重なっていれば、手前のもの
            return hits.reversed().max { $0.zIndex < $1.zIndex }
        }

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
            let shift = GoogleMap.shift(for: message, demos: parent.demos, joined: parent.joinedIDs)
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
            let point = mapView.projection.point(for: location)
            // 開始地点に立っていると、現在地の点がデモのピンに重なって、ピンより先に反応する
            if let demo = parent.demos.first(where: {
                let pin = mapView.projection.point(for: $0.startPoint.coordinate)
                return hypot(pin.x - point.x, pin.y - point.y) < 23
            }) {
                parent.onDemo(demo)
            } else {
                tapped(point, on: mapView)
            }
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
    /// デモの位置を合わせる、丸の中心の高さ
    static let demoCenter: CGFloat = 28

    /// デモは緑の丸で、名前があれば下に添える。参加中のデモは、小さな点にする（詳細は画面の上の見出しからも開ける）
    static func demo(title: String?, joined: Bool, pressed: Bool = false) -> UIImage {
        // 押している間は、丸だけを大きくする。絵の大きさと名前の位置は変えない
        let scale: CGFloat = pressed ? 1.08 : 1
        func circle(_ context: UIGraphicsImageRendererContext, x: CGFloat, draw: () -> Void) {
            context.cgContext.saveGState()
            context.cgContext.translateBy(x: x, y: demoCenter)
            context.cgContext.scaleBy(x: scale, y: scale)
            context.cgContext.translateBy(x: -x, y: -demoCenter)
            draw()
            context.cgContext.restoreGState()
        }
        if joined {
            // 小さな点でも押しやすいように、周りに余白を付ける
            let size = CGSize(width: 44, height: demoCenter * 2)
            return UIGraphicsImageRenderer(size: size).image { context in
                circle(context, x: size.width / 2) {
                    disc(in: CGRect(x: 13, y: demoCenter - 9, width: 18, height: 18), color: Theme.uiGreen, ring: 3)
                }
            }
        }
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingTail
        let font = UIFont.systemFont(ofSize: UIFont.preferredFont(forTextStyle: .caption1).pointSize, weight: .bold)
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: Theme.uiInk, .paragraphStyle: paragraph]
        let textWidth = title.map { min(ceil(($0 as NSString).size(withAttributes: attributes).width), 172) } ?? 0
        let labelHeight = ceil(font.lineHeight) + 8
        let height = title == nil ? demoCenter * 2 : demoCenter * 2 + labelHeight
        let size = CGSize(width: max(demoCenter * 2, textWidth + 16), height: height)
        return UIGraphicsImageRenderer(size: size).image { context in
            let area = CGRect(x: size.width / 2 - 23, y: demoCenter - 23, width: 46, height: 46)
            circle(context, x: size.width / 2) {
                disc(in: area, color: Theme.uiGreen, ring: 2.5)
                draw("megaphone", size: 18, weight: .regular, at: area)
            }
            guard let title else { return }
            let label = CGRect(x: (size.width - textWidth - 16) / 2, y: demoCenter * 2, width: textWidth + 16, height: labelHeight)
            Theme.uiBackground.setFill()
            UIBezierPath(roundedRect: label, cornerRadius: 5).fill()
            (title as NSString).draw(in: label.insetBy(dx: 8, dy: 4), withAttributes: attributes)
        }
    }

    /// メッセージのピンの大きさ。下の端の中央（しっぽの先）を、投稿の位置に合わせる
    private static let messageSize = CGSize(width: 36, height: 42)
    static let messageAnchor = CGPoint(x: 0.5, y: 1)
    /// 投稿の位置から見た、ピンの丸の中心。押した位置の判定に使う
    static let messageCenter = CGPoint(x: 0, y: -24)

    /// メッセージは丸に短いしっぽを付けて、白で縁取る。区分は色と絵の両方で分ける
    static func message(_ category: MessageCategory, pressed: Bool = false) -> UIImage {
        let color = category == .urgent ? Theme.uiRed : Theme.uiGreen
        let scale: CGFloat = pressed ? 1.1 : 1
        let size = CGSize(width: messageSize.width * scale, height: messageSize.height * scale)
        return UIGraphicsImageRenderer(size: size).image { context in
            context.cgContext.scaleBy(x: scale, y: scale)
            let circle = CGRect(x: 3, y: 3, width: 30, height: 30)
            let tail = UIBezierPath()
            tail.move(to: CGPoint(x: 11, y: 29))
            tail.addLine(to: CGPoint(x: 18, y: 40))
            tail.addLine(to: CGPoint(x: 25, y: 29))
            tail.close()
            UIColor.white.setStroke()
            tail.lineWidth = 4
            tail.stroke()
            UIColor.white.setFill()
            UIBezierPath(ovalIn: circle.insetBy(dx: -2, dy: -2)).fill()
            color.setFill()
            tail.fill()
            UIBezierPath(ovalIn: circle).fill()
            draw(category.symbol, size: 14, weight: .semibold, at: circle)
        }
    }

    private static func disc(in area: CGRect, color: UIColor, ring: CGFloat) {
        UIColor.white.setFill()
        UIBezierPath(ovalIn: area.insetBy(dx: -ring, dy: -ring)).fill()
        color.setFill()
        UIBezierPath(ovalIn: area).fill()
    }

    private static func draw(_ name: String, size: CGFloat, weight: UIImage.SymbolWeight, at area: CGRect) {
        let configuration = UIImage.SymbolConfiguration(pointSize: size, weight: weight)
        guard let symbol = UIImage(systemName: name, withConfiguration: configuration)?
            .withTintColor(.white, renderingMode: .alwaysOriginal) else { return }
        symbol.draw(at: CGPoint(x: area.midX - symbol.size.width / 2, y: area.midY - symbol.size.height / 2))
    }
}
