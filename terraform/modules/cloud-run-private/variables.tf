variable "project_id" {
  description = "GCP プロジェクト ID"
  type        = string
}

variable "region" {
  description = "Cloud Run / Artifact Registry / Cloud Build のリージョン"
  type        = string
  default     = "asia-northeast1"
}

variable "service_name" {
  description = "Cloud Run サービス名（SA やバケットの名前にも使う。英小文字・数字・ハイフン、20 文字以内推奨）"
  type        = string
}

variable "source_dir" {
  description = "Dockerfile を含むアプリのディレクトリ（terraform を実行するディレクトリからの相対パス、または絶対パス）"
  type        = string
}

variable "repository_id" {
  description = "Artifact Registry リポジトリ名"
  type        = string
  default     = "cloud-run"
}

variable "image_name" {
  description = "イメージ名。null なら service_name を使う"
  type        = string
  default     = null
}

variable "keep_image_versions" {
  description = "Artifact Registry に残すイメージの世代数（それより古く、30 日を過ぎたものは自動削除）"
  type        = number
  default     = 5
}

# ---------- Cloud Run ----------

variable "ingress" {
  description = "INGRESS_TRAFFIC_INTERNAL_ONLY（VPC・同一プロジェクト内からのみ）/ INGRESS_TRAFFIC_INTERNAL_LOAD_BALANCER"
  type        = string
  default     = "INGRESS_TRAFFIC_INTERNAL_ONLY"

  validation {
    condition     = contains(["INGRESS_TRAFFIC_INTERNAL_ONLY", "INGRESS_TRAFFIC_INTERNAL_LOAD_BALANCER"], var.ingress)
    error_message = "外部公開を防ぐため、INGRESS_TRAFFIC_ALL は指定できません。"
  }
}

variable "invoker_members" {
  description = "呼び出しを許可するメンバー（例: serviceAccount:xxx@...）。allUsers / allAuthenticatedUsers は不可"
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for m in var.invoker_members : !contains(["allUsers", "allAuthenticatedUsers"], m)])
    error_message = "allUsers / allAuthenticatedUsers は指定できません。"
  }
}

variable "container_port" {
  type    = number
  default = 8080
}

variable "cpu" {
  type    = string
  default = "1"
}

variable "memory" {
  type    = string
  default = "512Mi"
}

variable "min_instance_count" {
  type    = number
  default = 0
}

variable "max_instance_count" {
  type    = number
  default = 2
}

variable "environment_variables" {
  description = "コンテナの環境変数"
  type        = map(string)
  default     = {}
}

variable "runtime_service_account_roles" {
  description = "実行 SA に付与するプロジェクトレベルのロール"
  type        = list(string)
  default     = []
}

variable "deletion_protection" {
  description = "true にすると terraform destroy でサービスを削除できなくなる"
  type        = bool
  default     = false
}

# ---------- デプロイする主体 ----------

variable "deployer_service_account" {
  description = <<-EOT
    terraform を実行する SA のメールアドレス（GitHub Actions の WIF で使う SA）。
    指定すると、実行 SA / ビルド SA への actAs（roles/iam.serviceAccountUser）を付与する。
    デプロイ SA がプロジェクトレベルで serviceAccountUser 相当を持っていれば null でよい。
  EOT
  type        = string
  default     = null
}
