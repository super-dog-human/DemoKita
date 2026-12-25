# iOS

SwiftUI / iOS 17 以降。通信と認証のロジックは `DemoCounterKit`（Swift パッケージ）にある。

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
