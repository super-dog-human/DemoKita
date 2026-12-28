import DemoLogKit
import GoogleMaps
import UIKit

/// 人数の分布を、青から赤へのぼかしで地図に重ねる。にじむ幅は縮尺によらず画面上で一定にする。
/// タイルは別のスレッドから求められるので、持つ値は作った後に変えない
final class HeatmapLayer: GMSSyncTileLayer {
    /// 世界全体を 0〜1 にしたメルカトル座標と人数
    private let points: [(x: Double, y: Double, count: Double, size: Double)]
    /// この人数で赤になる
    private let peak: Double

    /// 1 つの点がにじむ半径。地図上の距離で決めて拡大や縮小に追従させ、
    /// 縮小しても小さくなりすぎない（ピンに隠れない）ように下限を設ける
    private static let radiusMeters = 40.0
    private static let maxPixels = 90.0
    private let metersAround: Double
    /// 画面の密度。高解像度の画面には 1 段細かいタイルが要求されるので、縮尺の判定に使う
    private let screenScale: Double
    private static let resolution = 128

    init(cells: [Cell], screenScale: Double) {
        self.screenScale = screenScale
        // 分布に出るのは 2 人から。2 人を淡い青にするため、1 人分を引いて色を決める
        points = cells.filter { $0.count > 1 }.map { cell in
            let sine = sin(cell.center.latitude * .pi / 180)
            return (x: (cell.center.longitude + 180) / 360,
                    y: 0.5 - log((1 + sine) / (1 - sine)) / (4 * .pi),
                    count: Double(cell.count - 1), size: Double(cell.size ?? 50))
        }
        // 人が少ないうちは、2 人が淡い青に見える程度にしておく
        peak = max(30, points.map(\.count).max() ?? 0)
        // 緯度の円周。表示するのは 1 つのデモの周辺なので、代表の緯度で足りる
        metersAround = 40_075_017 * cos((cells.first?.center.latitude ?? 35) * .pi / 180)
        super.init()
        tileSize = 512
    }

    override func tileFor(x: UInt, y: UInt, zoom: UInt) -> UIImage? {
        let side = Self.resolution
        // 世界全体の座標を、このタイル内の画素に直す
        let tiles = pow(2.0, Double(zoom))
        let scaled = Self.radiusMeters / (metersAround / (tiles * Double(side)))
        let radius = min(max(scaled, Self.minPixels(zoom: zoom)), Self.maxPixels)
        // 縁をぼかすため、正規分布で薄れさせ、半径の外側まで描く
        let floor = exp(-1.1 * 2.2 * 2.2)
        var density = [Double](repeating: 0, count: side * side)
        var empty = true
        // まとめたマスは、画面上で小さく見えるまで地図を引いたときだけ出す
        let metersPerPoint = metersAround / (tiles * 512) * screenScale
        for point in points where point.size <= 50 || point.size / metersPerPoint <= 40 {
            // まとめたマスは、隣とつながる形になるように広くぼかす
            let own = point.size <= 50 ? radius : max(radius, min(point.size * 0.6 / (metersAround / (tiles * Double(side))), Self.maxPixels))
            let reach = own * 2.2
            let cx = (point.x * tiles - Double(x)) * Double(side)
            let cy = (point.y * tiles - Double(y)) * Double(side)
            guard cx > -reach, cy > -reach, cx < Double(side) + reach, cy < Double(side) + reach else { continue }
            empty = false
            for py in max(0, Int(cy - reach))..<max(0, min(side, Int(cy + reach) + 1)) {
                for px in max(0, Int(cx - reach))..<max(0, min(side, Int(cx + reach) + 1)) {
                    let d = hypot(Double(px) - cx, Double(py) - cy) / own
                    if d < 2.2 { density[py * side + px] += point.count * (exp(-1.1 * d * d) - floor) / (1 - floor) }
                }
            }
        }
        if empty { return kGMSTileLayerNoTile }

        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let scale = log(1 + peak)
        for (index, value) in density.enumerated() where value > 0 {
            let color = Self.color(min(1, log(1 + value) / scale))
            // 乗算済みアルファ
            pixels[index * 4] = UInt8(color.r * color.a)
            pixels[index * 4 + 1] = UInt8(color.g * color.a)
            pixels[index * 4 + 2] = UInt8(color.b * color.a)
            pixels[index * 4 + 3] = UInt8(255 * color.a)
        }
        let image = pixels.withUnsafeMutableBytes { buffer in
            CGContext(data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage()
        }
        return image.map { UIImage(cgImage: $0) }
    }

    private static func minPixels(zoom: UInt) -> Double {
        // 広い範囲でも見落とさない大きさを保つ
        max(8, 11 - 0.75 * max(0, 16 - Double(zoom)))
    }

    /// 0（人がいない）〜1（最も多い）を色にする
    private static func color(_ t: Double) -> (r: Double, g: Double, b: Double, a: Double) {
        let stops: [(at: Double, r: Double, g: Double, b: Double, a: Double)] = [
            (0.00, 110, 80, 230, 0),
            (0.05, 100, 85, 240, 0.20),
            (0.11, 70, 100, 255, 0.40),
            (0.20, 40, 130, 255, 0.60),
            (0.35, 0, 220, 230, 0.65),
            (0.50, 40, 230, 60, 0.70),
            (0.70, 255, 235, 0, 0.75),
            (1.00, 240, 30, 0, 0.80),
        ]
        let upper = stops.firstIndex { $0.at >= t } ?? stops.count - 1
        let a = stops[max(0, upper - 1)], b = stops[upper]
        let f = b.at > a.at ? (t - a.at) / (b.at - a.at) : 0
        return (a.r + (b.r - a.r) * f, a.g + (b.g - a.g) * f, a.b + (b.b - a.b) * f, a.a + (b.a - a.a) * f)
    }
}
