# 外部からアクセスできない Cloud Run サービス
#   apps/hello-private をビルド → Artifact Registry に push → Cloud Run にデプロイ

variable "deployer_service_account" {
  description = "terraform を実行する SA（GitHub Actions では vars.GCP_SERVICE_ACCOUNT が渡される）"
  type        = string
  default     = null
}

module "cloud_run_private" {
  source = "./terraform/modules/cloud-run-private"

  project_id   = var.project_id
  region       = var.region
  service_name = "hello-private"
  source_dir   = "${path.root}/apps/hello-private"

  repository_id = "cloud-run"

  # 呼び出しを許可する主体（同一プロジェクト内の SA など）。空なら誰も呼べない
  invoker_members = []

  environment_variables = {
    LOG_LEVEL = "info"
  }

  deployer_service_account = var.deployer_service_account
}

output "cloud_run_private_uri" {
  value = module.cloud_run_private.service_uri
}

output "cloud_run_private_image" {
  value = module.cloud_run_private.image_uri
}
