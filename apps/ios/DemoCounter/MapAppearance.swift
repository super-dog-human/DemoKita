import GoogleMaps
import SwiftUI

/// 地図の見た目の設定。端末にだけ保存する
struct MapAppearance: Equatable {
    enum Preset: String, CaseIterable {
        case standard, lightGray, custom
        var label: String {
            switch self {
            case .standard: "標準"
            case .lightGray: "ライトグレー"
            case .custom: "自分で調整"
            }
        }
    }

    enum Base: String, CaseIterable {
        case normal, satellite, terrain
        var label: String {
            switch self {
            case .normal: "地図"
            case .satellite: "衛星写真"
            case .terrain: "地形"
            }
        }
    }

    enum Palette: String, CaseIterable {
        case standard, pale, dark
        var label: String {
            switch self {
            case .standard: "標準"
            case .pale: "淡い"
            case .dark: "暗い"
            }
        }
    }

    enum Roads: String, CaseIterable {
        case standard, strong, subtle
        var label: String {
            switch self {
            case .standard: "標準"
            case .strong: "強調"
            case .subtle: "控えめ"
            }
        }
    }

    var preset = Preset.standard
    var base = Base.normal
    var palette = Palette.standard
    var roads = Roads.standard
    var places = true
    var transit = true
    var traffic = false

    /// Google Maps の JSON スタイル。衛星写真では、文字と線にだけ効く
    private var rules: [[String: Any]] {
        func rule(_ feature: String? = nil, _ element: String? = nil, _ stylers: [String: Any]) -> [String: Any] {
            var rule: [String: Any] = ["stylers": stylers.map { [$0.key: $0.value] }]
            rule["featureType"] = feature
            rule["elementType"] = element
            return rule
        }
        var rules: [[String: Any]] = []
        switch palette {
        case .standard: break
        case .pale:
            rules.append(rule(nil, "geometry", ["saturation": -60]))
            rules.append(rule(nil, "geometry", ["lightness": 30]))
        case .dark:
            rules += [
                rule(nil, "geometry", ["color": "#242f3e"]),
                rule(nil, "labels.text.fill", ["color": "#c3ccd8"]),
                rule(nil, "labels.text.stroke", ["color": "#242f3e"]),
                rule("poi.park", "geometry", ["color": "#263c3f"]),
                rule("road", "geometry", ["color": "#46546a"]),
                rule("water", "geometry", ["color": "#17263c"]),
            ]
        }
        switch roads {
        case .standard: break
        case .strong:
            rules += [
                rule("road.highway", "geometry", ["color": "#f28c28"]),
                rule("road.arterial", "geometry", ["color": "#ffc658"]),
                rule("road.local", "geometry.stroke", ["color": "#8a8f99"]),
            ]
        case .subtle:
            rules += [
                rule("road", "geometry", ["lightness": palette == .dark ? -30 : 60]),
                rule("road", "labels", ["visibility": "off"]),
            ]
        }
        if !places { rules.append(rule("poi", "labels", ["visibility": "off"])) }
        if !transit { rules.append(rule("transit", nil, ["visibility": "off"])) }
        return rules
    }

    @MainActor func apply(to map: GMSMapView) {
        map.isTrafficEnabled = traffic
        // プリセットは地図の種類も含めて固定し、細かい指定は「自分で調整」のときだけ使う
        map.mapType = switch preset == .custom ? base : .normal {
        case .normal: .normal
        case .satellite: .hybrid
        case .terrain: .terrain
        }
        let json: String? = switch preset {
        case .standard: nil
        case .lightGray: MapPresets.lightGray
        case .custom: (try? JSONSerialization.data(withJSONObject: rules)).map { String(decoding: $0, as: UTF8.self) }
        }
        map.mapStyle = json.flatMap { try? GMSMapStyle(jsonString: $0) }
    }
}

/// 保存している設定
struct MapSettings: DynamicProperty {
    @AppStorage("mapPreset") var preset = MapAppearance.Preset.standard
    @AppStorage("mapBase") var base = MapAppearance.Base.normal
    @AppStorage("mapPalette") var palette = MapAppearance.Palette.standard
    @AppStorage("mapRoads") var roads = MapAppearance.Roads.standard
    @AppStorage("mapPlaces") var places = true
    @AppStorage("mapTransit") var transit = true
    @AppStorage("mapTraffic") var traffic = false

    var appearance: MapAppearance {
        MapAppearance(preset: preset, base: base, palette: palette, roads: roads, places: places, transit: transit, traffic: traffic)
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
            if settings.preset == .custom {
                Section {
                    Picker("種類", selection: settings.$base) {
                        ForEach(MapAppearance.Base.allCases, id: \.self) { Text($0.label) }
                    }
                    Picker("配色", selection: settings.$palette) {
                        ForEach(MapAppearance.Palette.allCases, id: \.self) { Text($0.label) }
                    }
                    Picker("道路", selection: settings.$roads) {
                        ForEach(MapAppearance.Roads.allCases, id: \.self) { Text($0.label) }
                    }
                    Toggle("施設の名前", isOn: settings.$places)
                    Toggle("駅と路線", isOn: settings.$transit)
                }
            }
            Section {
                Toggle("交通状況", isOn: settings.$traffic)
            }
        }
        .navigationTitle("地図の見た目")
    }
}
