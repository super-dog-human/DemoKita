import SwiftUI
import UIKit

/// 画面の色。端末のダークモードに合わせて切り替わる
enum Theme {
    static let background = dynamic(uiBackground, rgb(0.071, 0.090, 0.082))
    /// 地の色より手前に置く面
    static let card = dynamic(.white, rgb(0.122, 0.149, 0.137))
    /// 緑と赤。暗い地の上では明るくする
    static let green = dynamic(uiGreen, uiBrightGreen)
    static let red = dynamic(uiRed, rgb(0.90, 0.46, 0.42))
    /// 塗りの緑。ダークでは明るい緑にして、上に載せる文字と絵（onGreen）を濃くする
    static let greenFill = green
    static let onGreen = dynamic(.white, uiOnBrightGreen)
    /// 白い文字を載せる塗りの赤。暗くしても変えない
    static let redFill = Color(uiRed)
    static let ink = dynamic(uiInk, rgb(0.910, 0.933, 0.922))
    static let muted = dynamic(rgb(0.392, 0.431, 0.408), rgb(0.620, 0.670, 0.645))
    static let line = dynamic(rgb(0.86, 0.88, 0.87), rgb(0.200, 0.240, 0.222))
    /// タイムラインの文字。読みやすいように、ライトではほかの画面より濃くする
    static let timelineInk = dynamic(rgb(0.067, 0.110, 0.098), rgb(0.910, 0.933, 0.922))
    static let timelineMuted = dynamic(rgb(0.255, 0.298, 0.278), rgb(0.620, 0.670, 0.645))

    /// 地図のピンは画像にするので、切り替わらない色を使う
    static let uiBackground = rgb(0.953, 0.961, 0.957)
    static let uiGreen = rgb(0.180, 0.439, 0.353)
    static let uiBrightGreen = rgb(0.480, 0.820, 0.690)
    static let uiOnBrightGreen = rgb(0.060, 0.120, 0.100)
    /// 暗い地図の上の、ピンの縁
    static let uiDarkRing = rgb(0.200, 0.220, 0.212)
    static let uiRed = rgb(0.667, 0.275, 0.247)
    static let uiInk = rgb(0.161, 0.227, 0.212)

    private static func rgb(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat) -> UIColor {
        UIColor(red: red, green: green, blue: blue, alpha: 1)
    }

    private static func dynamic(_ light: UIColor, _ dark: UIColor) -> Color {
        Color(UIColor { $0.userInterfaceStyle == .dark ? dark : light })
    }
}

/// 区切りの線
struct Rule: View {
    var body: some View { Theme.line.frame(height: 1) }
}

/// 平らな切り替え。標準のものは iOS 26 でガラス風になり、ほかの部品と合わないので、自分で描く
struct FlatToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack {
                configuration.label
                Spacer(minLength: 16)
                Capsule()
                    .fill(configuration.isOn ? Theme.greenFill : Color.gray.opacity(0.35))
                    .frame(width: 46, height: 28)
                    .overlay(Circle().fill(configuration.isOn ? Theme.onGreen : .white).frame(width: 22, height: 22).padding(3), alignment: configuration.isOn ? .trailing : .leading)
                    .animation(.easeInOut(duration: 0.15), value: configuration.isOn)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // 読み上げには、標準の切り替えとして伝える
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) { configuration.label }.toggleStyle(SwitchToggleStyle())
        }
    }
}

/// 地図の上の丸いボタンの絵
struct RoundIcon: View {
    let symbol: String

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 19))
            .foregroundColor(Theme.green)
            .frame(width: 48, height: 48)
            .background(Circle().fill(Theme.background).shadow(color: .black.opacity(0.12), radius: 3, y: 1))
            .overlay(Circle().stroke(Theme.line))
    }
}

extension View {
    /// 区切りの線を、行の左の端から引く。iOS 15 は、文字の位置から引かれる
    @ViewBuilder func fullWidthSeparator() -> some View {
        if #available(iOS 16, *) {
            alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
        } else {
            self
        }
    }

    /// 一覧の地の色を、画面の色にそろえる
    @ViewBuilder func themedList() -> some View {
        if #available(iOS 16, *) {
            scrollContentBackground(.hidden).background(Theme.background)
        } else {
            background(Theme.background)
        }
    }
}
