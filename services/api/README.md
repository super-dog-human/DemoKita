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

通報はメールで届く。本文と、通報者と投稿者のアカウント ID が入る（[設定](../../apps/contact/README.md#投稿の通報のメール)）。投稿者を制限するには「投稿者ID」を指定する。通報はサーバーには残らない。メールを送れなかったときは、アプリにエラーが出て、`report_email` にアラートが届く。
`report_url` を設定していない環境は、内容をログに出して、アラートで知らせる。

```sh
GOOGLE_CLOUD_PROJECT=<プロジェクトID> npm run moderate -- restrict <投稿者ID>
GOOGLE_CLOUD_PROJECT=<プロジェクトID> npm run moderate -- release <accountId>   # 解除
```

制限された人には知らせない。投稿は本人にだけ見え、参加者の一覧では名前が初期値になる。参加人数には数える。
退会して登録し直すと、制限は引き継がれない。

## デモの登録

```sh
GOOGLE_CLOUD_PROJECT=<プロジェクトID> npm run import-demos -- demos.json
```

形式は [`demos.example.json`](demos.example.json) を参照。開催期間は最長 7 日。登録や修正は、反映まで最大 5 分かかる。参加できる範囲 `radiusMeters` は 100〜1000（省略すると 500）。 `id` には、democalendar.jp がそのデモに振っている番号を使う（一覧の行の `data-id="demo-12345"` なら `12345`）。Web の URL の `demo=` にもこの番号が出る。掲載のないデモ（試験用など）は、数字と重ならない名前を付ける。

## デモの取り込み

democalendar.jp のトップページに埋め込まれた当日のデモを、1 時間ごと（毎時 15 分）に取り込みます（`src/calendar.ts`）。**掲載元の許可を得るまでは動かしません。** 動かすときは `terraform.tfvars` に `calendar_import = true` を足して適用します。

- 対象は、今日の掲載で、承認済みの、オンラインでないもの。位置のないものは除きます。
- 終了時刻がなければ 23:59 にします。7 日を超えて続くデモは、1 日ごとに別のデモ（ID は `番号-日付`）にします。
- 中止になったデモは一覧から外します。掲載から消えただけのものは残します。手で変えた `radiusMeters` は残ります。
- 失敗すると何も書かず（書き込み中の失敗を除く）、`report_email` にアラートが届きます。同じ失敗の通知は 6 時間に 1 回までです。

## Web 版

`apps/web/public` を、API と同じ場所（`/`）で配信する。地図にデモとヒートマップを表示するだけで、
メッセージは出さず、参加もできない。

```
DEMOS=demos.json npm run dev   # http://127.0.0.1:8787/
```

地図は国土地理院の最適化ベクトルタイル（試験公開）を、Leaflet と MapLibre GL JS で表示する。API キーは要らない。テストは `apps/web` で `npm test`。

## App Store の審査用のデモ

審査担当者は開催日に会場にいないので、審査に出す版のアプリにだけ見えるデモを用意します。アプリはこのデモでは端末の位置を読まず、開始地点を送ります。参加者の分布と投稿の見本は、集計のときに入り、45 分ごとに作り直します。認証ログと Web 版のファイルは作りません。

1. 次のような JSON を `npm run import-demos` で登録します。`reviewVersion` は審査に出す版（`MARKETING_VERSION`）、`endAt` は自動で出なくなる日で、開始から 7 日以内です。

   ```json
   [{ "id": "review-demo", "title": "審査用デモ / Review Demo", "startAt": "2027-01-01T00:00:00+09:00", "endAt": "2027-01-07T23:59:00+09:00",
      "startPoint": { "latitude": 35.6759, "longitude": 139.7448 }, "reviewVersion": "1.0.0" }]
   ```

2. 審査メモ（App Review Notes）に、この仕組みと操作の手順（地図の下の一覧からデモを選んで「参加する」）を書きます。
3. App Store Connect では「手動でリリース」を選びます。審査に通ったら、公開する前に `endAt` を過去にして登録し直します（公開すると、同じ版の利用者に見えるため）。審査が長引くときは、新しい `startAt` と `endAt` で登録し直します。

## 古いコンテナイメージの自動削除

デプロイのたびに Artifact Registry（`gcf-artifacts`）にイメージが残り、保管料がかかります。リポジトリは Cloud Functions が作るので Terraform では管理せず、プロジェクトごとに一度だけ、関数ごとに新しい 2 個を残す設定を入れます。

```sh
gcloud artifacts repositories set-cleanup-policies gcf-artifacts --project PROJECT_ID --location asia-northeast1 \
  --policy infra/artifact-cleanup-policy.json --no-dry-run
```
