# cloud-run-private

外部からアクセスできない Cloud Run サービスを、コンテナイメージのビルドからデプロイまで Terraform で管理するモジュール。

```
source_dir (Dockerfile)
   │  terraform apply
   ▼
Cloud Build (gcloud builds submit, 専用 SA)
   │  push  …タグ = source_dir の内容ハッシュ
   ▼
Artifact Registry (DOCKER, 古いイメージは自動削除)
   │
   ▼
Cloud Run v2 service
   - ingress = INGRESS_TRAFFIC_INTERNAL_ONLY
   - allUsers に invoker を付けない（IAM 認証必須）
   - 専用の実行 SA
```

## 作成されるリソース

| リソース | 内容 |
|---|---|
| `google_project_service` | run / artifactregistry / cloudbuild / iam / storage API |
| `google_artifact_registry_repository` | Docker リポジトリ。最新 `keep_image_versions` 世代を残し、30 日超を削除 |
| `google_service_account.build` | Cloud Build 用 SA（logWriter、このリポジトリへの writer、ビルド用バケットのみ） |
| `google_storage_bucket.build` | ソースのステージングとビルドログ用（14 日で削除） |
| `terraform_data.image` | `gcloud builds submit` でビルド & push。ソースが変わったときだけ実行 |
| `google_service_account.runtime` | Cloud Run 実行 SA（既定ではロールなし） |
| `google_cloud_run_v2_service` | 内部のみの Cloud Run サービス |
| `google_cloud_run_v2_service_iam_member` | `invoker_members` に指定した主体だけ呼び出し可 |

## 「外部からアクセスできない」の中身

1. **ingress = 内部のみ**: インターネットからのリクエストは、たとえ ID トークンを付けていても 404 で拒否される。
   到達できるのは同じプロジェクト（または VPC SC 境界内）の VPC、Shared VPC、Cloud Scheduler / Pub/Sub / Workflows / Eventarc など。
2. **認証必須**: `allUsers` / `allAuthenticatedUsers` は変数のバリデーションで弾く。呼び出すには `roles/run.invoker` が必要。

`INGRESS_TRAFFIC_ALL` もバリデーションで指定できないようにしている。

## イメージの更新

`source_dir` 配下のファイルを変更して apply（GitHub Actions なら PR → main マージ）すると、

1. 内容ハッシュが変わってタグが変わる（plan に新しいイメージ URI が表示される）
2. `terraform_data.image` が作り直されて Cloud Build が走る
3. Cloud Run に新しいリビジョンがデプロイされる

変更がなければビルドもデプロイも行われない。

## terraform を実行する主体に必要な権限

- `roles/run.admin`
- `roles/artifactregistry.admin`
- `roles/cloudbuild.builds.editor`
- `roles/storage.admin`
- `roles/iam.serviceAccountAdmin`, `roles/resourcemanager.projectIamAdmin`
- `roles/serviceusage.serviceUsageAdmin`
- 実行 SA / ビルド SA への `roles/iam.serviceAccountUser`
  （`deployer_service_account` を指定するとモジュールが付与する。プロジェクトの Owner なら不要）
- 実行環境に `gcloud` が必要（GitHub Actions では `google-github-actions/setup-gcloud` で用意）

初回の apply では、付与した IAM の反映待ちでビルドやデプロイが権限エラーになることがある。その場合は再実行すれば通る。

## 動作確認のしかた

ingress が内部のみなので、手元の PC や Cloud Shell から `curl` しても 404 になる（これが期待どおり）。
内部から呼ぶには、例えば以下のどれかを使う。

- 同じプロジェクトの VPC 内の VM（限定公開の Google アクセスを有効にしたサブネット）から
  ```bash
  curl -H "Authorization: Bearer $(gcloud auth print-identity-token)" https://<service_uri>
  ```
  VM の SA を `invoker_members` に追加しておく。
- Cloud Scheduler の HTTP ジョブ（OIDC トークン付き）から呼ぶ。Scheduler の SA を `invoker_members` に追加する。
