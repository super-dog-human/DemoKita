# デモきた（DemoKita）

デモの会場付近にいたことを端末ごとに認証して記録し、参加人数を検証可能なログとして残すアプリ。

設計は [docs/design.md](docs/design.md) にまとめています。

## 構成

| ディレクトリ | 内容 |
| --- | --- |
| `apps/ios/` | iOS アプリ（SwiftUI）。Android 版は `apps/android/` に追加する |
| `apps/web/` | 見るだけの Web 版（地図とヒートマップの再生）。API と一緒に配信する |
| `apps/site/` | 紹介ページ（demokita.jp で配信する予定） |
| `apps/contact/` | 紹介ページのお問い合わせの受け取り（Google Apps Script） |
| `api/openapi.yaml` | API 定義。全クライアントとサーバーの正 |
| `docs/data-model.md` | サーバー側のデータ構造 |
| `services/api/` | Cloud Run functions のコード。全クライアントで共有する |
| `infra/terraform/` | Google Cloud のリソース定義 |

## インフラ

Google Cloud を使う。Terraform 1.10 以上と `gcloud` が必要。

| 環境 | 用途 | 認証 |
| --- | --- | --- |
| `envs/staging` | 開発用。実際の参加者のデータは入れない | 合言葉を知る人だけ。開発用の `dev` 方式とシミュレートされた位置を受け付ける |
| `envs/production` | 公開用 | App Attest と DeviceCheck だけ |

環境ごとに Google Cloud のプロジェクトを分ける。

### 事前準備（環境ごとに1回、手動）

```sh
gcloud auth login
gcloud auth application-default login
P=<プロジェクトID>
gcloud services enable secretmanager.googleapis.com storage.googleapis.com cloudresourcemanager.googleapis.com serviceusage.googleapis.com --project $P

# Terraform の state を置くバケット
gcloud storage buckets create gs://$P-tfstate --project $P --location asia-northeast1 --uniform-bucket-level-access --public-access-prevention
gcloud storage buckets update gs://$P-tfstate --versioning

# 秘密の値（state に残さないため、Terraform では作らない）
openssl rand -base64 48 | tr -d '\n' | gcloud secrets create demokita-session-token-key --project $P --data-file=-
openssl rand -base64 32 | tr -d '\n' | gcloud secrets create demokita-dev-access-key --project $P --data-file=-   # staging だけ
# DeviceCheck の鍵（production。staging で試す場合も。チーム ID と鍵の ID は terraform.tfvars に書く）
gcloud secrets create demokita-devicecheck-key --project $P --data-file=AuthKey_XXXXXXXXXX.p8
```

`backend.hcl.example` を `backend.hcl`、`terraform.tfvars.example` を `terraform.tfvars` にコピーして値を書く。

### 適用

```sh
(cd services/api && npm ci && npm run build)
cd infra/terraform/envs/staging
terraform init -backend-config=backend.hcl
terraform plan
terraform apply
```

### 注意

- 認証ログのバケットは保持期間を設定していて、その間は上書きも削除もできない。`log_retention_locked` を true にすると、設定を短くも外しもできなくなる（元に戻せない）。
- 送信元 IP を残さないため、Cloud Run のリクエストログは保存しない。
- 独自ドメイン（`api.demokita.jp`）の割り当ては、まだ定義していない。
- 初回の適用の後、[古いコンテナイメージの自動削除](services/api/README.md#古いコンテナイメージの自動削除)を設定する。

## ライセンス

[Apache License 2.0](LICENSE)
