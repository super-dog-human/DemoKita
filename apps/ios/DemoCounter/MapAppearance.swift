import GoogleMaps
import SwiftUI

/// 地図の見た目の設定。端末にだけ保存する
struct MapAppearance: Equatable {
    enum Preset: String, CaseIterable {
        case standard, lightGray, night, midnight
        var label: String {
            switch self {
            case .standard: "標準"
            case .lightGray: "ライトグレー"
            case .night: "ナイトビジョン"
            case .midnight: "ミッドナイト"
            }
        }
    }

    var preset = Preset.standard
    var traffic = false
    /// 施設（店舗、病院、公園、官公庁など）の名前とアイコン。地図の画面のボタンで切り替える
    var shops = true

    @MainActor func apply(to map: GMSMapView) {
        map.isTrafficEnabled = traffic
        var json: String? = switch preset {
        case .standard: nil
        case .lightGray: MapPresets.lightGray
        case .night: MapPresets.night
        case .midnight: MapPresets.midnight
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
    @AppStorage("mapTraffic") var traffic = false
    @AppStorage("mapShops") var shops = true

    var appearance: MapAppearance {
        MapAppearance(preset: preset, traffic: traffic, shops: shops)
    }
}

struct MapAppearanceView: View {
    private var settings = MapSettings()

    var body: some View {
        List {
            Section {
                Picker("スタイル", selection: settings.$preset) {
                    ForEach(MapAppearance.Preset.allCases, id: \.self) { Text($0.label) }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            }
            Section {
                Toggle("交通状況", isOn: settings.$traffic)
            }
        }
        .navigationTitle("地図の見た目")
    }
}
