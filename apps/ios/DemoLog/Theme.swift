import SwiftUI
import UIKit

/// 画面の色。明るい配色だけを使う
enum Theme {
    static let background = Color(uiBackground)
    static let green = Color(uiGreen)
    static let red = Color(uiRed)
    static let ink = Color(uiInk)
    static let muted = Color(uiMuted)
    static let line = Color(red: 0.86, green: 0.88, blue: 0.87)
    static let soft = Color(red: 0.90, green: 0.92, blue: 0.91)

    static let uiBackground = UIColor(red: 0.953, green: 0.961, blue: 0.957, alpha: 1)
    static let uiGreen = UIColor(red: 0.180, green: 0.439, blue: 0.353, alpha: 1)
    static let uiRed = UIColor(red: 0.667, green: 0.275, blue: 0.247, alpha: 1)
    static let uiInk = UIColor(red: 0.161, green: 0.227, blue: 0.212, alpha: 1)
    static let uiMuted = UIColor(red: 0.392, green: 0.431, blue: 0.408, alpha: 1)
}

/// 区切りの線
struct Rule: View {
    var body: some View { Theme.line.frame(height: 1) }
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
