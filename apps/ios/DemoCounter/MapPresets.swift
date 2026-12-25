/// 地図の見た目のプリセット。Google Maps の JSON スタイル
enum MapPresets {
    /// Snazzy Maps の「light gray」（https://snazzymaps.com/style/132/light-gray）が元。Snazzy Maps のスタイルは CC0。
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
    {"featureType":"poi","elementType":"labels.icon","stylers":[{"visibility":"off"}]},
    {"featureType":"poi","elementType":"labels","stylers":[{"visibility":"off"}]},
    {"featureType":"road.arterial","elementType":"geometry.stroke","stylers":[{"color":"#d6d6d6"}]},
    {"featureType":"road","elementType":"labels.icon","stylers":[{"visibility":"off"}]},
    {"featureType":"poi","elementType":"geometry.fill","stylers":[{"color":"#dadada"}]},
    {"featureType":"road","elementType":"geometry.fill","stylers":[{"color":"#ffffff"}]},
    {"featureType":"road","elementType":"labels.text.fill","stylers":[{"color":"#4a4a4a"}]},
    {"featureType":"road","elementType":"labels.text.stroke","stylers":[{"visibility":"off"}]}
    ]
    """

    /// Snazzy Maps の「simple night vision」（https://snazzymaps.com/style/127404/simple-night-vision-stranger-thing）が元。CC0
    static let night = """
    [
    {"featureType":"all","elementType":"all","stylers":[{"invert_lightness":true},{"saturation":-9},{"lightness":0},{"visibility":"simplified"}]},
    {"featureType":"landscape.man_made","elementType":"all","stylers":[{"weight":1}]},
    {"featureType":"road.highway","elementType":"all","stylers":[{"weight":0.49}]},
    {"featureType":"road.highway","elementType":"labels","stylers":[{"visibility":"on"},{"weight":0.01},{"lightness":-7},{"saturation":-35}]},
    {"featureType":"road.highway","elementType":"labels.text","stylers":[{"visibility":"on"}]},
    {"featureType":"road.highway","elementType":"labels.text.stroke","stylers":[{"visibility":"off"}]},
    {"featureType":"road.highway","elementType":"labels.icon","stylers":[{"visibility":"on"}]}
    ]
    """

    static let midnight = """
    [
    {"featureType":"all","elementType":"labels.text.fill","stylers":[{"color":"#ffffff"}]},
    {"featureType":"all","elementType":"labels.text.stroke","stylers":[{"color":"#000000"},{"lightness":13}]},
    {"featureType":"administrative","elementType":"geometry.fill","stylers":[{"color":"#000000"}]},
    {"featureType":"administrative","elementType":"geometry.stroke","stylers":[{"color":"#144b53"},{"lightness":14},{"weight":1.4}]},
    {"featureType":"landscape","elementType":"all","stylers":[{"color":"#08304b"}]},
    {"featureType":"poi","elementType":"geometry","stylers":[{"color":"#0c4152"},{"lightness":5}]},
    {"featureType":"road.highway","elementType":"geometry.fill","stylers":[{"color":"#000000"}]},
    {"featureType":"road.highway","elementType":"geometry.stroke","stylers":[{"color":"#0b434f"},{"lightness":25}]},
    {"featureType":"road.arterial","elementType":"geometry.fill","stylers":[{"color":"#000000"}]},
    {"featureType":"road.arterial","elementType":"geometry.stroke","stylers":[{"color":"#0b3d51"},{"lightness":16}]},
    {"featureType":"road.local","elementType":"geometry","stylers":[{"color":"#000000"}]},
    {"featureType":"transit","elementType":"all","stylers":[{"color":"#146474"}]},
    {"featureType":"water","elementType":"all","stylers":[{"color":"#021019"}]}
    ]
    """
}
