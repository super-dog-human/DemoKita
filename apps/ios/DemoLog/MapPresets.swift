/// 地図の見た目のプリセット。Google Maps の JSON スタイル
enum MapPresets {
    /// 画面の配色に合わせた、緑がかった灰色の地図。道路を白、公園と水面を薄い色にする
    static let standard = style(Palette(
        label: "#6b7470", labelStroke: "#f3f5f4",
        land: "#e3e6e5", poi: "#dde2e0", park: "#d5dfda", water: "#cfdbde",
        road: "#f9faf9", arterialStroke: "#c3c8c6", highwayStroke: "#b6bcb9",
        transit: "#ced3d1", boundary: "#bcc3c0"))

    /// 暗い地図。表示するものと隠すものは明るい地図と同じで、色だけを変える
    static let dark = style(Palette(
        label: "#8f9894", labelStroke: "#1b1f1e",
        land: "#232826", poi: "#272d2b", park: "#2a332f", water: "#182022",
        road: "#383e3c", arterialStroke: "#474e4b", highwayStroke: "#545c59",
        transit: "#353c39", boundary: "#454d4a"))

    private struct Palette {
        let label, labelStroke, land, poi, park, water, road, arterialStroke, highwayStroke, transit, boundary: String
    }

    private static func style(_ c: Palette) -> String {
        """
        [
        {"featureType":"all","elementType":"labels.text.fill","stylers":[{"color":"\(c.label)"}]},
        {"featureType":"all","elementType":"labels.text.stroke","stylers":[{"color":"\(c.labelStroke)"},{"weight":2}]},
        {"featureType":"landscape","elementType":"geometry.fill","stylers":[{"color":"\(c.land)"}]},
        {"featureType":"poi","elementType":"geometry.fill","stylers":[{"color":"\(c.poi)"}]},
        {"featureType":"poi.park","elementType":"geometry.fill","stylers":[{"color":"\(c.park)"}]},
        {"featureType":"water","elementType":"geometry.fill","stylers":[{"color":"\(c.water)"}]},
        {"featureType":"road","elementType":"geometry.fill","stylers":[{"color":"\(c.road)"}]},
        {"featureType":"road","elementType":"geometry.stroke","stylers":[{"visibility":"off"}]},
        {"featureType":"road.arterial","elementType":"geometry.stroke","stylers":[{"visibility":"on"},{"color":"\(c.arterialStroke)"}]},
        {"featureType":"road.highway","elementType":"geometry.stroke","stylers":[{"visibility":"on"},{"color":"\(c.highwayStroke)"}]},
        {"featureType":"road","elementType":"labels.icon","stylers":[{"visibility":"off"}]},
        {"featureType":"transit.line","elementType":"geometry","stylers":[{"color":"\(c.transit)"}]},
        {"featureType":"administrative.land_parcel","elementType":"labels","stylers":[{"visibility":"off"}]},
        {"featureType":"administrative","elementType":"geometry","stylers":[{"color":"\(c.boundary)"}]}
        ]
        """
    }
}
