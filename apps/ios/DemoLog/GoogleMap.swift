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
    /// 地図に指が触れたとき。タップの通知はダブルタップを待つぶん遅れるので、触れた時点で知らせる
    var onTouch: () -> Void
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

    /// 投稿のピンを、本来の位置からずらして描く量（画面上の点）。デモのピンの 50m 以内のときだけ
    static func shift(for message: Message, demos: [Demo]) -> CGPoint {
        demos.contains { $0.distance(to: message.position) <= 50 }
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
            // 会場の周り（横幅で 750m ほど）が映る縮尺
            map.camera = GMSCameraPosition(target: here.coordinate, zoom: 16)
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

        let drawn = Drawn(messages: messages.map(\.id), demos: demos.map(\.id), joined: joinedIDs, language: AppLanguage.current, dark: appearance.dark)
        guard drawn != coordinator.drawn else { return }
        coordinator.drawn = drawn
        for marker in coordinator.messageMarkers + coordinator.demoMarkers { marker.map = nil }
        coordinator.messageMarkers = messages.map { message in
            let marker = GMSMarker(position: message.position.coordinate)
            marker.icon = PinImage.message(message.category, dark: appearance.dark)
            marker.title = "\(message.category.label): \(message.text)"
            marker.userData = message.id
            // デモのピンの下に隠れる投稿（開始地点の近く）は、ピンの左上の角にずらして手前に描く
            let shift = Self.shift(for: message, demos: demos)
            marker.groundAnchor = CGPoint(
                x: PinImage.messageAnchor.x - shift.x / marker.icon!.size.width,
                y: PinImage.messageAnchor.y - shift.y / marker.icon!.size.height
            )
            marker.zIndex = shift == .zero ? 2 : 4
            // 下に隠れたピンがタップを先に受け取らないように、ピンはすべて自分で判定する
            marker.isTappable = false
            marker.map = map
            return marker
        }
        coordinator.demoMarkers = demos.map { demo in
            let marker = GMSMarker(position: demo.startPoint.coordinate)
            marker.title = tr(joinedIDs.contains(demo.id) ? "参加中のデモ: %@" : "デモ: %@", demo.title)
            marker.userData = demo.id
            // デモのピンは、重ならないメッセージより手前に置く
            marker.zIndex = 3
            // 標準の当たり判定は画像の四角全体で、デモ名の幅だけ円の左右まで押せてしまう
            marker.isTappable = false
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
        var dark: Bool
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
        /// ピンの下に出すデモ名。参加中のデモは地図の見出しに名前が出るので、出さない
        private func label(_ demo: Demo) -> String? {
            parent.joinedIDs.contains(demo.id) ? nil : demo.title
        }

        /// 縮尺に合わせて、デモ名の有無を切り替える。ピンの大きさは変えない
        func styleDemos(on map: GMSMapView) {
            // 起動直後の縮尺（16）から、およそ 4 倍より広く引いたら名前を消す
            let titled = map.camera.zoom >= 14
            for marker in demoMarkers {
                guard let demo = parent.demos.first(where: { $0.id == marker.userData as? String }) else { continue }
                let icon = PinImage.demo(title: titled ? label(demo) : nil, joined: parent.joinedIDs.contains(demo.id), dark: parent.appearance.dark)
                marker.icon = icon
                marker.groundAnchor = CGPoint(x: 0.5, y: PinImage.demoCenter / icon.size.height)
            }
        }

        init(_ parent: GoogleMap) { self.parent = parent }

        /// 指が触れている間の見た目を、元に戻す処理。触れているピンがなければ nil
        private var restore: (() -> Void)?
        private var pressStart = CGPoint.zero
        /// 指を離したら、ピンを押したことにする
        private var tappable = false
        /// 指の操作で、地図が動いている（惰性で流れている間も含む）
        private var moving = false

        func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }

        /// 押している間は、ピンを半透明にする
        @objc func press(_ gesture: UILongPressGestureRecognizer) {
            if gesture.state == .began { parent.onTouch() }
            guard let map = gesture.view as? GMSMapView else { return }
            let point = gesture.location(in: map)
            switch gesture.state {
            case .began:
                release(after: 0)
                pressStart = point
                // 流れている地図を指で止めたときは、押したことにしない
                tappable = !moving
                guard let marker = marker(at: point, on: map) else { return }
                restore = dim(marker, on: map)
            case .changed:
                // 指を動かしたら、地図を動かす操作なので戻す
                if hypot(point.x - pressStart.x, point.y - pressStart.y) > 10 {
                    tappable = false
                    release(after: 0)
                }
            case .ended:
                // 地図のタップの通知はダブルタップを待つぶん遅れるので、自分で調べてすぐ開く
                release(after: 0.15)
                if tappable { tap(pressStart, on: map) }
            default:
                // すぐに指を離しても、変化が見えるようにする
                release(after: 0.15)
            }
        }

        /// ピンを半透明にして、元に戻す処理を返す
        private func dim(_ marker: GMSMarker, on map: GMSMapView) -> () -> Void {
            // デモは、名前を変えず、丸だけを半透明にした絵に差し替える
            if let demo = parent.demos.first(where: { $0.id == marker.userData as? String }) {
                let icon = marker.icon
                let title = map.camera.zoom >= 14 ? label(demo) : nil
                marker.icon = PinImage.demo(title: title, joined: parent.joinedIDs.contains(demo.id), pressed: true, dark: parent.appearance.dark)
                return { marker.icon = icon }
            }
            // 重なったメッセージは、押すとまとめて開くので、まとめて半透明にする
            guard let top = parent.messages.first(where: { $0.id == marker.userData as? String }) else { return {} }
            let center = bubble(top, on: map)
            let restores = messageMarkers.compactMap { other -> (() -> Void)? in
                guard let message = parent.messages.first(where: { $0.id == other.userData as? String }) else { return nil }
                let p = bubble(message, on: map)
                let distance = hypot(p.x - center.x, p.y - center.y)
                guard distance < 22 else { return nil }
                // ほぼ同じ位置のピンは、半透明だと透けて重なって見えるので、手前の 1 つだけを残す
                other.opacity = other === marker ? 0.6 : distance < 6 ? 0 : 0.6
                return { other.opacity = 1 }
            }
            return { restores.forEach { $0() } }
        }

        private func release(after delay: TimeInterval) {
            guard let restore else { return }
            self.restore = nil
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: restore)
        }

        /// 押した位置のピン。絵の上を押していれば手前のもの。外れていれば、近くのメッセージ（小さいので少し広めに取る）
        private func marker(at point: CGPoint, on map: GMSMapView) -> GMSMarker? {
            func distance(_ marker: GMSMarker) -> CGFloat? {
                guard let message = parent.messages.first(where: { $0.id == marker.userData as? String }) else { return nil }
                let p = bubble(message, on: map)
                return hypot(p.x - point.x, p.y - point.y)
            }
            let drawn = (demoMarkers + messageMarkers).filter { marker in
                if let distance = distance(marker) { return distance <= 17 }
                guard let demo = parent.demos.first(where: { $0.id == marker.userData as? String }) else { return false }
                let p = map.projection.point(for: marker.position)
                return PinImage.demoContains(CGPoint(x: point.x - p.x, y: point.y - p.y), title: map.camera.zoom >= 14 ? label(demo) : nil)
            }
            // 重なっていれば、手前のもの
            if let front = drawn.reversed().max(by: { $0.zIndex < $1.zIndex }) { return front }
            return messageMarkers.compactMap { marker in distance(marker).map { (marker, $0) } }
                .filter { $0.1 < 22 }
                .min { $0.1 < $1.1 }?.0
        }

        func mapView(_ mapView: GMSMapView, willMove gesture: Bool) {
            guard gesture else { return }
            moving = true
            // 指 2 本で拡大や回転を始めたときも、押したことにしない
            tappable = false
        }

        func mapView(_ mapView: GMSMapView, idleAt position: GMSCameraPosition) {
            moving = false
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

        /// ピンを押していれば、デモは詳細を開き、メッセージは重なっているものをまとめて渡して選んでもらう
        private func tap(_ point: CGPoint, on map: GMSMapView) {
            guard let front = marker(at: point, on: map) else { return }
            if let demo = parent.demos.first(where: { $0.id == front.userData as? String }) {
                parent.onDemo(demo)
            } else if let top = parent.messages.first(where: { $0.id == front.userData as? String }) {
                let center = bubble(top, on: map)
                parent.onMessages(parent.messages.filter {
                    let p = bubble($0, on: map)
                    return hypot(p.x - center.x, p.y - center.y) < 22
                })
            }
        }
    }
}

/// ピンの絵。iOS 15 でも描けるように、UIKit で描く
enum PinImage {
    /// デモの位置を合わせる、丸の中心の高さ
    static let demoCenter: CGFloat = 28

    private static var demoTitleAttributes: [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingTail
        let font = UIFont.systemFont(ofSize: UIFont.preferredFont(forTextStyle: .caption1).pointSize, weight: .bold)
        return [.font: font, .foregroundColor: Theme.uiInk, .paragraphStyle: paragraph]
    }

    /// デモ名の札の大きさ
    private static func demoLabelSize(_ title: String) -> CGSize {
        let size = (title as NSString).size(withAttributes: demoTitleAttributes)
        return CGSize(width: min(ceil(size.width), 172) + 16, height: ceil(size.height) + 8)
    }

    /// デモのピンの、丸かデモ名を押したか。offset は丸の中心から見た位置
    static func demoContains(_ offset: CGPoint, title: String?) -> Bool {
        if hypot(offset.x, offset.y) <= 26 { return true }
        guard let title else { return false }
        let label = demoLabelSize(title)
        return CGRect(x: -label.width / 2, y: demoCenter, width: label.width, height: label.height).contains(offset)
    }

    /// デモは緑の丸で、名前があれば下に添える。参加中は緑と白を反転して右上にチェックの印を付ける（印があるので、色に頼らず見分けられる）
    static func demo(title: String?, joined: Bool, pressed: Bool = false, dark: Bool) -> UIImage {
        // 暗い地図では明るい緑にして、上の絵を濃くする。参加中はその反対
        let green = dark ? Theme.uiBrightGreen : Theme.uiGreen
        let onGreen = dark ? Theme.uiOnBrightGreen : .white
        let ring = dark ? Theme.uiDarkRing : .white
        // 押している間は、丸だけを半透明にする。名前は変えない
        func circle(_ context: UIGraphicsImageRendererContext, draw: () -> Void) {
            context.cgContext.saveGState()
            context.cgContext.setAlpha(pressed ? 0.6 : 1)
            context.cgContext.beginTransparencyLayer(auxiliaryInfo: nil)
            draw()
            context.cgContext.endTransparencyLayer()
            context.cgContext.restoreGState()
        }
        let attributes = demoTitleAttributes
        let labelSize = title.map(demoLabelSize) ?? .zero
        let size = CGSize(width: max(demoCenter * 2, labelSize.width), height: demoCenter * 2 + labelSize.height)
        return UIGraphicsImageRenderer(size: size).image { context in
            let area = CGRect(x: size.width / 2 - 23, y: demoCenter - 23, width: 46, height: 46)
            circle(context) {
                if joined {
                    // 参加前の白い縁まで含めた大きさを、緑の縁の白い丸にする
                    disc(in: area.insetBy(dx: 1.5, dy: 1.5), color: onGreen, ring: 4, ringColor: green)
                    draw("megaphone", size: 18, weight: .regular, at: area, color: green)
                    let badge = CGRect(x: area.midX + 7, y: area.midY - 25, width: 18, height: 18)
                    disc(in: badge, color: green, ring: 2, ringColor: ring)
                    draw("checkmark", size: 9, weight: .bold, at: badge, color: onGreen)
                } else {
                    disc(in: area, color: green, ring: 2.5, ringColor: ring)
                    draw("megaphone", size: 18, weight: .regular, at: area, color: onGreen)
                }
            }
            guard let title else { return }
            let label = CGRect(x: (size.width - labelSize.width) / 2, y: demoCenter * 2, width: labelSize.width, height: labelSize.height)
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
    static func message(_ category: MessageCategory, dark: Bool) -> UIImage {
        let color = category == .urgent ? Theme.uiRed : dark ? Theme.uiBrightGreen : Theme.uiGreen
        let onColor = category != .urgent && dark ? Theme.uiOnBrightGreen : .white
        return UIGraphicsImageRenderer(size: messageSize).image { _ in
            let circle = CGRect(x: 3, y: 3, width: 30, height: 30)
            let tail = UIBezierPath()
            tail.move(to: CGPoint(x: 11, y: 29))
            tail.addLine(to: CGPoint(x: 18, y: 40))
            tail.addLine(to: CGPoint(x: 25, y: 29))
            tail.close()
            let ring = dark ? Theme.uiDarkRing : .white
            ring.setStroke()
            tail.lineWidth = 4
            tail.stroke()
            ring.setFill()
            UIBezierPath(ovalIn: circle.insetBy(dx: -2, dy: -2)).fill()
            color.setFill()
            tail.fill()
            UIBezierPath(ovalIn: circle).fill()
            // ピンは小さいので、一覧の絵から囲みを外した形にする
            draw(category == .urgent ? "exclamationmark" : "ellipsis", size: category == .urgent ? 13.5 : 18, weight: .bold, at: circle, color: onColor)
        }
    }

    private static func disc(in area: CGRect, color: UIColor, ring: CGFloat, ringColor: UIColor = .white) {
        ringColor.setFill()
        UIBezierPath(ovalIn: area.insetBy(dx: -ring, dy: -ring)).fill()
        color.setFill()
        UIBezierPath(ovalIn: area).fill()
    }

    private static func draw(_ name: String, size: CGFloat, weight: UIImage.SymbolWeight, at area: CGRect, color: UIColor = .white) {
        let configuration = UIImage.SymbolConfiguration(pointSize: size, weight: weight)
        guard let symbol = UIImage(systemName: name, withConfiguration: configuration)?
            .withTintColor(color, renderingMode: .alwaysOriginal) else { return }
        symbol.draw(at: CGPoint(x: area.midX - symbol.size.width / 2, y: area.midY - symbol.size.height / 2))
    }
}
