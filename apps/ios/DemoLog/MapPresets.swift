/// 地図の見た目のプリセット。Google Maps の JSON スタイル
enum MapPresets {
    /// Snazzy Maps の「light gray」（https://snazzymaps.com/style/132/light-gray）が元。Snazzy Maps のスタイルは CC0。
    /// 店舗の名前はどのスタイルでも出すので、施設を隠す指定は外している。
    /// 通りの名前が読みやすいように、最後の 3 行で道路を白、文字を濃く、縁取りなしにしている
    static let lightGray = """
    [
    {"featureType":"water","elementType":"geometry.fill","stylers":[{"color":"#d3d3d3"}]},
    {"featureType":"transit","stylers":[{"color":"#808080"},{"visibility":"off"}]},
    {"featureType":"road.highway","elementType":"geometry.stroke","stylers":[{"visibility":"on"},{"color":"#b3b3b3"}]},
    {"featureType":"road.highway","elementType":"geometry.fill","stylers":[{"color":"#ffffff"}]},
    {"featureType":"road.local","elementType":"geometry.fill","stylers":[{"visibility":"on"},{"color":"#ffffff"},{"weight":1.8}]},
    {"featureType":"road.local","elementType":"geometry.stroke","stylers":[{"color":"#d7d7d7"}]},
    {"featureType":"poi","elementType":"geometry.fill","stylers":[{"visibility":"on"},{"color":"#ebebeb"}]},
    {"featureType":"administrative","elementType":"geometry","stylers":[{"color":"#a7a7a7"}]},
    {"featureType":"road.arterial","elementType":"geometry.fill","stylers":[{"color":"#ffffff"}]},
    {"featureType":"landscape","elementType":"geometry.fill","stylers":[{"visibility":"on"},{"color":"#efefef"}]},
    {"featureType":"road","elementType":"labels.text.fill","stylers":[{"color":"#696969"}]},
    {"featureType":"administrative","elementType":"labels.text.fill","stylers":[{"visibility":"on"},{"color":"#737373"}]},
    {"featureType":"road.arterial","elementType":"geometry.stroke","stylers":[{"color":"#d6d6d6"}]},
    {"featureType":"road","elementType":"labels.icon","stylers":[{"visibility":"off"}]},
    {"featureType":"poi","elementType":"geometry.fill","stylers":[{"color":"#dadada"}]},
    {"featureType":"road","elementType":"geometry.fill","stylers":[{"color":"#ffffff"}]},
    {"featureType":"road","elementType":"labels.text.fill","stylers":[{"color":"#4a4a4a"}]},
    {"featureType":"road","elementType":"labels.text.stroke","stylers":[{"visibility":"off"}]}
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
