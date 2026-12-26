import DemoCounterKit
import GoogleMaps
import SwiftUI

/// 地図の見た目の設定。端末にだけ保存する
struct MapAppearance: Equatable {
    enum Preset: String, CaseIterable {
        case standard, lightGray, night
        var label: String {
            switch self {
            case .standard: tr("標準")
            case .lightGray: tr("ライトグレー")
            case .night: tr("ナイトビジョン")
            }
        }
    }

    var preset = Preset.standard
    /// 施設（店舗、病院、公園、官公庁など）の名前とアイコン。地図の画面のボタンで切り替える
    var shops = true

    @MainActor func apply(to map: GMSMapView) {
        var json: String? = switch preset {
        case .standard: nil
        case .lightGray: MapPresets.lightGray
        case .night: MapPresets.night
        }
        if !shops {
            let rule = #"{"featureType":"poi","elementType":"labels","stylers":[{"visibility":"off"}]}"#
            json = json.map { $0.prefix(upTo: $0.lastIndex(of: "]")!) + ",\(rule)]" } ?? "[\(rule)]"
        }
        map.mapStyle = json.flatMap { try? GMSMapStyle(jsonString: $0) }
    }
}

/// 保存している設定
struct MapSettings: DynamicProperty {
    @AppStorage("mapPreset") var preset = MapAppearance.Preset.standard
    @AppStorage("mapShops") var shops = true

    var appearance: MapAppearance {
        MapAppearance(preset: preset, shops: shops)
    }
}
