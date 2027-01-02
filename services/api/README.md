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

形式は [`demos.example.json`](demos.example.json) を参照。開催期間は最長 7 日。登録や修正は、反映まで最大 5 分かかる。参加できる範囲 `radiusMeters` は 100〜1000（省略すると 500）。 `id` は運営者が付ける（英数字と `-` `_`、64 文字まで）。Web の URL の `demo=` にも出る。デモの情報は、主催者の許可を得たものだけを登録する。

## まとめて登録する（運営者の手元の画面）

```sh
GOOGLE_CLOUD_PROJECT=<プロジェクトID> npm run collect   # http://127.0.0.1:8790/
```

告知の URL を何行も貼り付けて読み取り、内容と位置を直して、選んだものを登録します。判定と位置の決め方は掲載の依頼と同じで、メールは送らず、件数の上限もありません。「一覧」のタブには、掲載中のほかに、未掲載のもの（この画面で読み取って登録していない分と、共有の依頼で掲載しなかった分）が出ます。未掲載の記録は 100 日で消えます。依頼した人の情報は含みません。Firestore には `gcloud auth application-default login` の認証でつなぎます。Gemini の鍵は、`GEMINI_API_KEY` がなければ Secret Manager の `Demokita-staging-gemini`（`GEMINI_SECRET` で変更）から読みます。掲載中のデモは、内容の修正と取り下げができます。取り下げたデモは、地図や一覧に出ず、参加や投稿もできなくなります（参加済みの人は終了できます）。データは消さないので、掲載に戻せます。画面の上部に接続先を表示します。名前が `-staging` で終わるプロジェクトは青、ほかは本番として赤です。このMac だけから使え、外部には公開しません。

## 掲載の依頼

アプリの共有シートから告知の URL を送ると、`POST /v1/submissions` が Gemini（url_context と構造化出力）でページを読みます。

- **自動で掲載**（掲載した内容をメールで知らせる）: Gemini が掲載可とし、ページの取得に成功し、名称・主催者・会場・開催日・開始時刻がそろい、禁止語と重複がなく、位置が確定したもの。位置は、掲載済みの同じ会場か、番地まである住所（国土地理院の住所検索）からだけ決める
- **人が確認**: それ以外。理由と `import-demos` 用の JSON をメールで送る
- **掲載しない**: デモの告知ではないものなど。メールで知らせる。democalendar.jp の URL は常に断る

動かすには、Gemini の API キーを Secret Manager に登録し、`terraform.tfvars` の `gemini_secret` にそのシークレット名を書いて適用します。登録しなければ、すべて人の確認になります。無料枠は、送った内容が Google の製品改善に使われます（送るのは公開ページの URL だけです）。`auto_publish = false` にすると、自動では掲載しません。

掲載の依頼は、アプリのアカウントを使いません。共有の拡張機能が、DeviceCheck のトークンと端末ごとの識別子（`share-…`）を送るので、アプリを開いていなくても依頼できます。1 識別子あたり 1 日 5 件、全体で 1 日 100 件までです。DeviceCheck を使えないローカルのサーバーやシミュレータからは依頼できません。\n\n依頼のメールには、依頼した人のアカウント ID が載ります。悪用は `npm run moderate -- restrict <accountId>` で止められます。

複数回開くデモは、回ごとに別のデモとして掲載します（これからの分が 7 回以内の場合）。日ごとに時刻や会場が違っていても、分かれば回ごとの内容で載せます。過ぎた回は載せません。夜通し続くものは 1 件にします。会場の位置は、掲載済みの同じ会場、番地まである住所の検索、Gemini の推定の順で決めます。推定は、住所の検索結果から 2km 以上離れていれば人が確認します（住所がなければ照らせないので、メールの地図で確かめてください）。

X の投稿は、ページに本文がないので、API サーバーが X の埋め込み用の公開 API（oEmbed）で本文を取り、Gemini に渡します。画像に書かれた内容は読めません。

### デモの報告

デモ詳細から「中止または終了している」「予定が変更されている」「暴力的・差別的なデモである」「その他」を報告できます。運営者にメールで知らせるだけで、掲載は自動では変わりません。

### 修正の依頼

アプリのデモの詳細から、`POST /v1/demos/{demoId}/corrections` に、直す項目（名称・開催日・開始時刻・終了時刻・会場・主催者）と根拠の URL を送ります。すべての項目がページの記載と一致し、会場を変える場合は位置も確定できたときだけ自動で反映し、直す前の内容をメールで知らせます。democalendar.jp の URL は Gemini に読ませず、人が確認します。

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
