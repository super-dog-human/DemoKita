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

## デモの登録

```sh
TABLE_NAME=democounter-dev npm run import-demos -- demos.json
```

形式は [`demos.example.json`](demos.example.json) を参照。
