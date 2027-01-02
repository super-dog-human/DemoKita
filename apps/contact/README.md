# お問い合わせフォーム

画面は紹介ページの `apps/site/contact.html`、受け取りはこのディレクトリの `Code.gs`（Google Apps Script）。届いた内容はメールで通知し、ほかには保存しない。

## 配置（本名が出ないよう、このアプリ専用の Google アカウントで行う）

1. https://script.google.com で新しいプロジェクトを作り、`Code.gs` の内容を貼る
2. 通知先を変えるときは、「プロジェクトの設定」のスクリプト プロパティに `NOTIFY_TO` を追加する
3. 「デプロイ」→「新しいデプロイ」→ 種類は「ウェブアプリ」。実行するユーザーは「自分」、アクセスできるユーザーは「全員」
4. 表示された `/exec` で終わる URL を、`apps/site/contact.html` の `ENDPOINT` に書く

コードを直したら「デプロイを管理」から新しいバージョンにする（URL は変わらない）。

## 投稿の通報のメール

API サーバーは、アプリからの投稿の通報もこのスクリプトに送る。合言葉を決めて、次の 3 か所に設定する。

1. Secret Manager の `demokita-report-token`（下のコマンド）
2. スクリプト プロパティの `REPORT_TOKEN`（同じ値）
3. `terraform.tfvars` の `report_url`（`/exec` の URL）

```sh
openssl rand -hex 32 | tr -d '\n' | gcloud secrets create demokita-report-token --project <プロジェクトID> --data-file=-
gcloud secrets versions access latest --secret demokita-report-token --project <プロジェクトID> | pbcopy
```
