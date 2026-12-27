# API

API 定義は [`api/openapi.yaml`](../../api/openapi.yaml)。

```sh
npm ci
npm test          # App Attest の検証は Apple 公開のサンプルで確かめる
npm run typecheck
npm run build     # クラウドに渡すソースを作る。terraform の前に実行する
```

Firestore 版の保存先は、エミュレータで同じテストを流して確かめる（Java 21 が必要）。

```sh
gcloud emulators firestore start --host-port=127.0.0.1:8686
FIRESTORE_EMULATOR_HOST=127.0.0.1:8686 GOOGLE_CLOUD_PROJECT=demo-test npm test   # 別の端末で
```

## ローカルで動かす

クラウドなしで動く。データはメモリに置き、終了すると消える。

```sh
DEMOS=demos.example.json npm run dev                                   # この Mac だけ
HOST=0.0.0.0 ALLOW_SIMULATED=1 DEMOS=demos.json npm run dev            # 同じ LAN の実機、シミュレータ
```

ローカルサーバーは端末が本物かを確かめない（`dev` 方式）。インターネットに公開しないこと。
クラウドでは、合言葉で守った staging だけが `dev` 方式を受け付ける。

## 通報への対応

通報はメール（Cloud Monitoring のアラート）で届き、内容はログの `jsonPayload.message` にある。投稿者を制限するには、通知にある `demoId` と `messageId` を指定する。

```sh
GOOGLE_CLOUD_PROJECT=<プロジェクトID> npm run moderate -- restrict <demoId> <messageId>
GOOGLE_CLOUD_PROJECT=<プロジェクトID> npm run moderate -- release <accountId>   # 解除
```

制限された人には知らせない。投稿は本人にだけ見え、参加者の一覧では名前が初期値になる。参加人数には数える。
退会して登録し直すと、制限は引き継がれない。

## デモの登録

```sh
GOOGLE_CLOUD_PROJECT=<プロジェクトID> npm run import-demos -- demos.json
```

形式は [`demos.example.json`](demos.example.json) を参照。参加できる範囲 `radiusMeters` は 100〜1000（省略すると 500）。

## Web 版

`apps/web/public` を、API と同じ場所（`/`）で配信する。見るだけで、参加と投稿はできない。通報はできる。

```
MAPS_WEB_KEY=… DEMOS=demos.json npm run dev   # http://127.0.0.1:8787/
```

`MAPS_WEB_KEY` は Maps JavaScript API のキー。ページに含まれて公開されるので、iOS 用とは別に発行し、
「ウェブサイト」（参照元）の制限と、API の制限（Maps JavaScript API のみ）を付ける。
クラウドでは `terraform.tfvars` の `maps_web_key` に書く。テストは `apps/web` で `npm test`。

地図の読み込みは、サーバーが1日290回まで数え、超えた日は地図の代わりにお詫びを出す。
あわせて Google 側の割り当て（Map loads per day）を300回にして、キーを抜き取られた場合の費用を抑える。
どちらも太平洋時間の0時（日本時間16〜17時）に戻る。
