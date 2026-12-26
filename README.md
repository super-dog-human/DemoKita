# デモしるべ（DemoSirube）

デモの会場付近にいたことを端末ごとに認証して記録し、参加人数を検証可能なログとして残すアプリ。

Design Doc: https://claude.ai/artifact/ELxWYRGJVCUvy1pPtJpmFs

## 構成

| ディレクトリ | 内容 |
| --- | --- |
| `apps/ios/` | iOS アプリ（SwiftUI）。Android 版・Web 版は `apps/android/`、`apps/web/` に追加する |
| `api/openapi.yaml` | API 定義。全クライアントとサーバーの正 |
| `services/api/` | Lambda のコード。全クライアントで共有する |
| `infra/terraform/` | AWS のリソース定義 |

## インフラ

Terraform 1.10 以上が必要。環境は `envs/dev` と `envs/prod` に分ける。

### 事前準備（環境ごとに1回、手動）

1. state を保存する S3 バケットを作る（バージョニング有効）
2. `backend.hcl.example` を `backend.hcl` にコピーしてバケット名を書く
3. SSM Parameter Store に SecureString を登録する（値を state に残さないため、Terraform では作らない）
   - `/demosirube/<env>/session-token-key` : セッショントークンの署名鍵
   - `/demosirube/<env>/devicecheck-key` : DeviceCheck 用の秘密鍵（.p8 の中身）

### 独自ドメイン（任意）

`demosirube.jp` を取得し、Route 53 にホストゾーンを作ってから、各環境の `main.tf` の `api_domain_name` を有効にする。

### 適用

`terraform.tfvars.example` を `terraform.tfvars` にコピーして値を書いてから実行する。

```sh
(cd services/api && npm ci && npm run build)
cd infra/terraform/envs/dev
terraform init -backend-config=backend.hcl
terraform plan
terraform apply
```

### 適用後（環境ごとに1回、手動）

通報の通知先を、SNS トピック `demosirube-<env>-reports` に購読登録する（メールの場合は確認メールの承認が必要）。

### 注意

認証ログのバケットは S3 Object Lock を使う。初期設定は `GOVERNANCE`（権限があれば解除できる）。
`COMPLIANCE` に変えると、保持期間が過ぎるまで root ユーザーでもオブジェクトを削除できない。

## ライセンス

[Apache License 2.0](LICENSE)
