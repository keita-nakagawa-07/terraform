output "service_name" {
  value = google_cloud_run_v2_service.this.name
}

output "service_uri" {
  description = "サービスの URL（ingress が内部のみのため、インターネットからは到達できない）"
  value       = google_cloud_run_v2_service.this.uri
}

output "image_uri" {
  description = "デプロイしたイメージ"
  value       = local.image_uri
}

output "repository_url" {
  value = "${var.region}-docker.pkg.dev/${var.project_id}/${google_artifact_registry_repository.this.repository_id}"
}

output "runtime_service_account" {
  value = google_service_account.runtime.email
}

output "build_service_account" {
  value = google_service_account.build.email
}
