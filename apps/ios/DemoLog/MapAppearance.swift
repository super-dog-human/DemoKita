import DemoLogKit
import GoogleMaps
import SwiftUI

/// 地図の見た目の設定。端末にだけ保存する
struct MapAppearance: Equatable {
    enum Preset: String, CaseIterable {
        case light, dark, night
        var label: String {
            switch self {
            case .light: tr("ライト")
            case .dark: tr("ダーク")
            case .night: tr("ナイトビジョン")
            }
        }
    }

    var preset = Preset.light
    /// 施設（店舗、病院、公園、官公庁など）の名前とアイコン。地図の画面のボタンで切り替える
    var shops = true

    @MainActor func apply(to map: GMSMapView) {
        // ダークは、Google Maps の見た目をそのまま使う。
        // ほかは明るい地図を元にした指定なので、明るい地図に重ねる
        map.overrideUserInterfaceStyle = preset == .dark ? .dark : .light
        var json: String? = switch preset {
        case .light: MapPresets.standard
        case .dark: nil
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
    @AppStorage("mapPreset") var preset = MapAppearance.Preset.light
    @AppStorage("mapShops") var shops = true

    var appearance: MapAppearance {
        MapAppearance(preset: preset, shops: shops)
    }
}
