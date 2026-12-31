import DemoLogKit
import GoogleMaps
import SwiftUI

/// 地図の見た目の設定。端末にだけ保存する
struct MapAppearance: Equatable {
    enum Preset: String, CaseIterable {
        case auto, light, dark
        var label: String {
            switch self {
            case .auto: tr("自動")
            case .light: tr("ライト")
            case .dark: tr("ダーク")
            }
        }
    }

    /// 「自動」は、端末の設定をもとに決めた後の値
    var dark = false
    /// 施設（店舗、病院、公園、官公庁など）の名前とアイコン。地図の画面のボタンで切り替える
    var shops = false

    @MainActor func apply(to map: GMSMapView) {
        // ダークは、Google Maps の見た目をそのまま使う。
        // ほかは明るい地図を元にした指定なので、明るい地図に重ねる
        map.overrideUserInterfaceStyle = dark ? .dark : .light
        var json: String? = dark ? nil : MapPresets.standard
        if !shops {
            let rule = #"{"featureType":"poi","elementType":"labels","stylers":[{"visibility":"off"}]}"#
            json = json.map { $0.prefix(upTo: $0.lastIndex(of: "]")!) + ",\(rule)]" } ?? "[\(rule)]"
        }
        map.mapStyle = json.flatMap { try? GMSMapStyle(jsonString: $0) }
    }
}

/// 保存している設定
struct MapSettings: DynamicProperty {
    @AppStorage("mapPreset") var preset = MapAppearance.Preset.auto
    @AppStorage("mapShops") var shops = false

    func isDark(systemDark: Bool) -> Bool {
        preset == .dark || (preset == .auto && systemDark)
    }

    func appearance(systemDark: Bool) -> MapAppearance {
        MapAppearance(dark: isDark(systemDark: systemDark), shops: shops)
    }

    /// 端末がダークモードか。画面は明るい配色に固定しているので、固定の影響を受けない画面全体の値を読む
    @MainActor static var systemDark: Bool { UIScreen.main.traitCollection.userInterfaceStyle == .dark }
}
