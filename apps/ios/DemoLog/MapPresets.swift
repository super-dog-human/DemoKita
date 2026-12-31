/// 地図の見た目のプリセット。Google Maps の JSON スタイル
enum MapPresets {
    /// 画面の配色に合わせた、緑がかった灰色の地図。道路を白、公園と水面を薄い色にする
    static let standard = """
    [
    {"featureType":"all","elementType":"labels.text.fill","stylers":[{"color":"#6b746e"}]},
    {"featureType":"all","elementType":"labels.text.stroke","stylers":[{"color":"#f3f5f4"},{"weight":2}]},
    {"featureType":"landscape","elementType":"geometry.fill","stylers":[{"color":"#e3e6e4"}]},
    {"featureType":"poi","elementType":"geometry.fill","stylers":[{"color":"#dde2df"}]},
    {"featureType":"poi.park","elementType":"geometry.fill","stylers":[{"color":"#d5dfd8"}]},
    {"featureType":"water","elementType":"geometry.fill","stylers":[{"color":"#cfdbde"}]},
    {"featureType":"road","elementType":"geometry.fill","stylers":[{"color":"#f9faf9"}]},
    {"featureType":"road","elementType":"geometry.stroke","stylers":[{"visibility":"off"}]},
    {"featureType":"road.arterial","elementType":"geometry.stroke","stylers":[{"visibility":"on"},{"color":"#c3c8c5"}]},
    {"featureType":"road.highway","elementType":"geometry.stroke","stylers":[{"visibility":"on"},{"color":"#b6bcb8"}]},
    {"featureType":"road","elementType":"labels.icon","stylers":[{"visibility":"off"}]},
    {"featureType":"transit.line","elementType":"geometry","stylers":[{"color":"#ced3d0"}]},
    {"featureType":"poi","elementType":"labels.icon","stylers":[{"visibility":"off"}]},
    {"featureType":"administrative.land_parcel","elementType":"labels","stylers":[{"visibility":"off"}]},
    {"featureType":"administrative","elementType":"geometry","stylers":[{"color":"#bcc3bf"}]}
    ]
    """

    /// Snazzy Maps の「simple night vision」（https://snazzymaps.com/style/127404/simple-night-vision-stranger-thing）が元。CC0。
    /// 有機 EL の端末で電池が長持ちするように、最後の 2 行で陸地と施設の面を真っ黒にしている
    static let night = """
    [
    {"featureType":"all","elementType":"all","stylers":[{"invert_lightness":true},{"saturation":-9},{"lightness":0},{"visibility":"simplified"}]},
    {"featureType":"landscape.man_made","elementType":"all","stylers":[{"weight":1}]},
    {"featureType":"road.highway","elementType":"all","stylers":[{"weight":0.49}]},
    {"featureType":"road.highway","elementType":"labels","stylers":[{"visibility":"on"},{"weight":0.01},{"lightness":-7},{"saturation":-35}]},
    {"featureType":"road.highway","elementType":"labels.text","stylers":[{"visibility":"on"}]},
    {"featureType":"road.highway","elementType":"labels.text.stroke","stylers":[{"visibility":"off"}]},
    {"featureType":"road.highway","elementType":"labels.icon","stylers":[{"visibility":"on"}]},
    {"featureType":"landscape","elementType":"geometry.fill","stylers":[{"color":"#000000"}]},
    {"featureType":"poi","elementType":"geometry.fill","stylers":[{"color":"#000000"}]}
    ]
    """
}
