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

    @MainActor func apply(to map: GMSMapView) {
        map.isTrafficEnabled = traffic
        let json: String? = switch preset {
        case .standard: nil
        case .lightGray: MapPresets.lightGray
        case .night: MapPresets.night
        case .midnight: MapPresets.midnight
        }
        map.mapStyle = json.flatMap { try? GMSMapStyle(jsonString: $0) }
    }
}

/// 保存している設定
struct MapSettings: DynamicProperty {
    @AppStorage("mapPreset") var preset = MapAppearance.Preset.standard
    @AppStorage("mapTraffic") var traffic = false

    var appearance: MapAppearance {
        MapAppearance(preset: preset, traffic: traffic)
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
