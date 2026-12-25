# API

API 定義は [`api/openapi.yaml`](../../api/openapi.yaml)。

```sh
npm ci
npm test          # App Attest の検証は Apple 公開のサンプルで確かめる
npm run typecheck
npm run build     # Lambda 用。terraform の前に実行する
```

## ローカルで動かす

AWS なしで動く。データはメモリに置き、終了すると消える。

```sh
DEMOS=demos.example.json npm run dev                                   # この Mac だけ
HOST=0.0.0.0 ALLOW_SIMULATED=1 DEMOS=demos.json npm run dev            # 同じ LAN の実機、シミュレータ
```

ローカルサーバーは端末が本物かを確かめない（`dev` 方式）。インターネットに公開しないこと。
Lambda のコードには `dev` 方式は含まれない。

## 通報への対応

通報は SNS で届く。投稿者を制限するには、通知にある `demoId` と `messageId` を指定する。

```sh
TABLE_NAME=democounter-prod npm run moderate -- restrict <demoId> <messageId>
TABLE_NAME=democounter-prod npm run moderate -- release <accountId>   # 解除
```

制限された人には知らせない。投稿は本人にだけ見え、参加者の一覧では名前が初期値になる。参加人数には数える。
退会して登録し直すと、制限は引き継がれない。

## デモの登録

```sh
TABLE_NAME=democounter-dev npm run import-demos -- demos.json
```

形式は [`demos.example.json`](demos.example.json) を参照。
