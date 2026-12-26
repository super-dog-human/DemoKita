import Foundation

/// 画面の言語。訳はアプリの <言語>.lproj/Localizable.strings にある。
/// 端末の設定に合わせるほか、アプリの中で選べる
public enum AppLanguage {
    /// 選べる言語と、その言語での呼び名
    public static let choices = [
        (code: "ja", name: "日本語"), (code: "en", name: "English"), (code: "zh-Hans", name: "简体中文"),
        (code: "zh-Hant", name: "繁體中文"), (code: "ko", name: "한국어"),
        (code: "vi", name: "Tiếng Việt"), (code: "ne", name: "नेपाली"), (code: "id", name: "Bahasa Indonesia"),
    ]

    /// 選んだ言語。nil は端末の設定に合わせる。
    /// iOS の設定アプリでアプリごとに選んだ言語と、同じ場所に保存する
    public static var selected: String? {
        get {
            let domain = UserDefaults.standard.persistentDomain(forName: Bundle.main.bundleIdentifier ?? "")
            return (domain?["AppleLanguages"] as? [String])?.first.map(match)
        }
        set {
            if let newValue {
                UserDefaults.standard.set([newValue], forKey: "AppleLanguages")
            } else {
                UserDefaults.standard.removeObject(forKey: "AppleLanguages")
            }
        }
    }

    public static var current: String {
        selected ?? match(UserDefaults.standard.stringArray(forKey: "AppleLanguages")?.first ?? "ja")
    }

    public static var locale: Locale { Locale(identifier: current) }

    /// 対応していない言語は、英語にする（一覧の先頭が、合うものがないときの値になる）
    private static func match(_ preference: String) -> String {
        let codes = ["en"] + choices.map(\.code).filter { $0 != "en" }
        return Bundle.preferredLocalizations(from: codes, forPreferences: [preference]).first ?? "en"
    }
}

/// 画面の言葉を、選んだ言語にする。訳がなければ日本語のまま
public func tr(_ key: String, _ args: CVarArg...) -> String {
    let bundle = Bundle.main.path(forResource: AppLanguage.current, ofType: "lproj").flatMap(Bundle.init(path:)) ?? .main
    let format = bundle.localizedString(forKey: key, value: key, table: nil)
    return args.isEmpty ? format : String(format: format, arguments: args)
}
