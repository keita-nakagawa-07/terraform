locals {
  apis = [
    "run.googleapis.com",
    "artifactregistry.googleapis.com",
    "cloudbuild.googleapis.com",
    "iam.googleapis.com",
    "storage.googleapis.com",
  ]

  image_name = coalesce(var.image_name, var.service_name)

  # source_dir 配下の全ファイルのハッシュ。1 ファイルでも変わればタグが変わり、再ビルド・再デプロイされる
  source_files = sort(fileset(var.source_dir, "**"))
  source_hash = sha1(join("", [
    for f in local.source_files : "${f}:${filesha1("${var.source_dir}/${f}")}"
  ]))
  image_tag = substr(local.source_hash, 0, 12)

  image_uri = "${var.region}-docker.pkg.dev/${var.project_id}/${google_artifact_registry_repository.this.repository_id}/${local.image_name}:${local.image_tag}"

  # 未指定（null / 空文字）なら actAs の付与をスキップ
  deployer_member = coalesce(var.deployer_service_account, "-") == "-" ? null : "serviceAccount:${var.deployer_service_account}"
}

# ---------------------------------------------------------------
# API 有効化
# ---------------------------------------------------------------
resource "google_project_service" "apis" {
  for_each           = toset(local.apis)
  project            = var.project_id
  service            = each.value
  disable_on_destroy = false
}

# ---------------------------------------------------------------
# Artifact Registry
# ---------------------------------------------------------------
resource "google_artifact_registry_repository" "this" {
  project       = var.project_id
  location      = var.region
  repository_id = var.repository_id
  format        = "DOCKER"
  description   = "Cloud Run 用コンテナイメージ"

  cleanup_policy_dry_run = false

  cleanup_policies {
    id     = "keep-recent"
    action = "KEEP"
    most_recent_versions {
      keep_count = var.keep_image_versions
    }
  }

  cleanup_policies {
    id     = "delete-old"
    action = "DELETE"
    condition {
      older_than = "2592000s" # 30 日
    }
  }

  depends_on = [google_project_service.apis]
}

# ---------------------------------------------------------------
# Cloud Build 用 SA とバケット（ソースのステージング + ビルドログ）
# ---------------------------------------------------------------
resource "google_service_account" "build" {
  project      = var.project_id
  account_id   = substr("${var.service_name}-build", 0, 30)
  display_name = "${var.service_name} Cloud Build"
  depends_on   = [google_project_service.apis]
}

resource "google_project_iam_member" "build_log_writer" {
  project = var.project_id
  role    = "roles/logging.logWriter"
  member  = google_service_account.build.member
}

# プッシュ権限はこのリポジトリだけに絞る
resource "google_artifact_registry_repository_iam_member" "build_writer" {
  project    = var.project_id
  location   = google_artifact_registry_repository.this.location
  repository = google_artifact_registry_repository.this.name
  role       = "roles/artifactregistry.writer"
  member     = google_service_account.build.member
}

resource "google_storage_bucket" "build" {
  project                     = var.project_id
  name                        = "${var.project_id}-${var.service_name}-build"
  location                    = var.region
  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"
  force_destroy               = true

  lifecycle_rule {
    condition { age = 14 }
    action { type = "Delete" }
  }

  depends_on = [google_project_service.apis]
}

resource "google_storage_bucket_iam_member" "build" {
  bucket = google_storage_bucket.build.name
  role   = "roles/storage.objectAdmin"
  member = google_service_account.build.member
}

resource "google_service_account_iam_member" "deployer_build_act_as" {
  count              = local.deployer_member == null ? 0 : 1
  service_account_id = google_service_account.build.name
  role               = "roles/iam.serviceAccountUser"
  member             = local.deployer_member
}

# ---------------------------------------------------------------
# コンテナイメージのビルド → Artifact Registry へ push
#   ソースのハッシュが変わったときだけ Cloud Build を実行する
# ---------------------------------------------------------------
resource "terraform_data" "image" {
  triggers_replace = {
    image_uri = local.image_uri
  }

  provisioner "local-exec" {
    command = <<-EOT
      gcloud builds submit "${var.source_dir}" \
        --project="${var.project_id}" \
        --region="${var.region}" \
        --tag="${local.image_uri}" \
        --service-account="${google_service_account.build.id}" \
        --gcs-source-staging-dir="gs://${google_storage_bucket.build.name}/source" \
        --gcs-log-dir="gs://${google_storage_bucket.build.name}/logs" \
        --quiet
    EOT
  }

  depends_on = [
    google_project_iam_member.build_log_writer,
    google_artifact_registry_repository_iam_member.build_writer,
    google_storage_bucket_iam_member.build,
    google_service_account_iam_member.deployer_build_act_as,
  ]
}

# ---------------------------------------------------------------
# Cloud Run 実行 SA
# ---------------------------------------------------------------
resource "google_service_account" "runtime" {
  project      = var.project_id
  account_id   = substr("${var.service_name}-run", 0, 30)
  display_name = "${var.service_name} Cloud Run runtime"
  depends_on   = [google_project_service.apis]
}

resource "google_project_iam_member" "runtime" {
  for_each = toset(var.runtime_service_account_roles)
  project  = var.project_id
  role     = each.value
  member   = google_service_account.runtime.member
}

resource "google_service_account_iam_member" "deployer_runtime_act_as" {
  count              = local.deployer_member == null ? 0 : 1
  service_account_id = google_service_account.runtime.name
  role               = "roles/iam.serviceAccountUser"
  member             = local.deployer_member
}

# ---------------------------------------------------------------
# Cloud Run サービス（外部からアクセス不可）
#   - ingress: 内部トラフィックのみ（インターネットからのリクエストは 404 で拒否）
#   - 認証必須: allUsers に invoker を付けない
# ---------------------------------------------------------------
resource "google_cloud_run_v2_service" "this" {
  project             = var.project_id
  name                = var.service_name
  location            = var.region
  ingress             = var.ingress
  deletion_protection = var.deletion_protection

  template {
    service_account = google_service_account.runtime.email

    scaling {
      min_instance_count = var.min_instance_count
      max_instance_count = var.max_instance_count
    }

    containers {
      # plan 時点でタグが確定するので、どのイメージに切り替わるかを plan で確認できる
      image = local.image_uri

      ports {
        container_port = var.container_port
      }

      resources {
        limits = {
          cpu    = var.cpu
          memory = var.memory
        }
      }

      dynamic "env" {
        for_each = var.environment_variables
        content {
          name  = env.key
          value = env.value
        }
      }
    }
  }

  depends_on = [
    terraform_data.image, # イメージの push 完了後にデプロイ
    google_project_iam_member.runtime,
    google_service_account_iam_member.deployer_runtime_act_as,
  ]
}

resource "google_cloud_run_v2_service_iam_member" "invoker" {
  for_each = toset(var.invoker_members)
  project  = var.project_id
  location = google_cloud_run_v2_service.this.location
  name     = google_cloud_run_v2_service.this.name
  role     = "roles/run.invoker"
  member   = each.value
}
