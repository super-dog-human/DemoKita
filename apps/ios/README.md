# iOS

SwiftUI / iOS 15 以降。通信と認証のロジックは `DemoCounterKit`（Swift パッケージ）にある。

## 手元の設定

`Local.xcconfig` を作る（コミットしない）。

```
DEVELOPMENT_TEAM = （チーム ID）
// 無料の Personal Team で試すときは、本番と別のバンドル ID にする
APP_BUNDLE_ID = （例: com.example.democounter.dev）
// 実機から Mac の開発サーバーにつなぐとき
API_BASE_URL[config=Debug][sdk=iphoneos*] = http:/$()/（Mac の名前）.local:8787/v1
```

## 署名方式

| 構成 | 方式 | 条件 |
| --- | --- | --- |
| Debug | `dev`（端末内の鍵の署名のみ） | ローカル開発サーバー専用。本番の API は受け付けない |
| Release | App Attest + DeviceCheck | 有料の Apple Developer Program が必要 |

## テスト

ローカル開発サーバー（[services/api](../../services/api/README.md)）を `ALLOW_SIMULATED=1` で起動し、今日のデモを登録してから実行する。

```sh
# 通信と認証の結合テスト
(cd DemoCounterKit && DEMOCOUNTER_URL=http://127.0.0.1:8787/v1 swift test)

# 画面のテスト。シミュレータの位置をデモの開始地点の近くにしておく
xcrun simctl location booted set 35.6774,139.7462
xcodebuild -project DemoCounter.xcodeproj -scheme DemoCounter -destination 'platform=iOS Simulator,name=iPhone 17' test
```

## Google Maps の API キー

地図には Google Maps SDK for iOS を使う。Google Cloud で「Maps SDK for iOS」を有効にして API キーを作り、`Local.xcconfig` に書く（コミットしない）。

```
GOOGLE_MAPS_API_KEY = （キー）
```

キーはアプリに埋め込まれるので、必ず「iOS アプリ」（使うバンドル ID）と「Maps SDK for iOS」に制限する。キーがなければ、地図の代わりに説明を表示する。
SDK は端末の識別子などを Google に送る（同梱の `PrivacyInfo.xcprivacy` を参照）。

## 画面の言葉

日本語の文をキーにして、`DemoCounter/<言語>.lproj/Localizable.strings` に訳を置く。コードでは `tr("…")` を使う。言語を足すときは、`.lproj` を増やし、`AppLanguage.choices` と Xcode の `knownRegions` に加える。
