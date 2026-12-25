import DemoCounterKit
import GoogleMaps
import UIKit

/// 人数の分布を、青から赤へのぼかしで地図に重ねる。にじむ幅は縮尺によらず画面上で一定にする。
/// タイルは別のスレッドから求められるので、持つ値は作った後に変えない
final class HeatmapLayer: GMSSyncTileLayer {
    /// 世界全体を 0〜1 にしたメルカトル座標と人数
    private let points: [(x: Double, y: Double, count: Double)]
    /// この人数で赤になる
    private let peak: Double

    /// 1 つの点がにじむ半径。地図上の距離で決めて拡大や縮小に追従させ、
    /// 通りが見える縮尺では小さくなりすぎない（ピンに隠れない）ようにし、広い範囲では一緒に小さくする
    private static let radiusMeters = 27.0
    private static let maxPixels = 43.0
    private let metersAround: Double
    private static let resolution = 128

    init(cells: [Cell]) {
        points = cells.map { cell in
            let sine = sin(cell.center.latitude * .pi / 180)
            return (x: (cell.center.longitude + 180) / 360,
                    y: 0.5 - log((1 + sine) / (1 - sine)) / (4 * .pi),
                    count: Double(cell.count))
        }
        // 人が少ないうちは、1 人が青く見える程度にしておく
        peak = max(30, Double(cells.map(\.count).max() ?? 0))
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
        var density = [Double](repeating: 0, count: side * side)
        var empty = true
        for point in points {
            let cx = (point.x * tiles - Double(x)) * Double(side)
            let cy = (point.y * tiles - Double(y)) * Double(side)
            guard cx > -radius, cy > -radius, cx < Double(side) + radius, cy < Double(side) + radius else { continue }
            empty = false
            for py in max(0, Int(cy - radius))..<max(0, min(side, Int(cy + radius) + 1)) {
                for px in max(0, Int(cx - radius))..<max(0, min(side, Int(cx + radius) + 1)) {
                    let d = hypot(Double(px) - cx, Double(py) - cy) / radius
                    if d < 1 { density[py * side + px] += point.count * pow(1 - d * d, 2) }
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
        max(3.5, 11 - 2 * max(0, 16 - Double(zoom)))
    }

    /// 0（人がいない）〜1（最も多い）を色にする
    private static func color(_ t: Double) -> (r: Double, g: Double, b: Double, a: Double) {
        let stops: [(at: Double, r: Double, g: Double, b: Double, a: Double)] = [
            (0.00, 90, 90, 255, 0),
            (0.08, 90, 90, 255, 0.40),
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
