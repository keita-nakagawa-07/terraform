# terraform

GitHub Actions（Workload Identity 連携）で `terraform plan` / `apply` を実行する個人用 GCP 環境。

| パス | 内容 |
|---|---|
| `main.tf` | backend / provider（CI が実行するルート） |
| `cloud_run_private.tf` | 外部からアクセスできない Cloud Run サービス（モジュール呼び出し） |
| `terraform/modules/cloud-run-private/` | イメージのビルド → Artifact Registry → Cloud Run デプロイのモジュール（[README](terraform/modules/cloud-run-private/README.md)） |
| `apps/hello-private/` | 上記でデプロイするアプリ（Dockerfile + Flask） |
| `terraform/cloudrun/` | Cloud Run functions 用の構成（単独で実行） |

PR を作ると plan 結果がコメントされ、main にマージすると apply される。`apps/` 配下の変更でもワークフローが動き、イメージが再ビルドされる。
