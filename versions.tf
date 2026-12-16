terraform {
  required_version = ">= 1.5.0"

  required_providers {
    google = {
      source = "hashicorp/google"
      # machine_config.machine_type was added in v6.31.0 (GA); v6.41.0+ avoids
      # early update issues when updating machine_type and cpu_count together.
      # For automatic retries on concurrent instance updates and universal
      # deletion_policy on google_alloydb_instance, use v8.x (latest: v8.12.0).
      version = ">= 6.41.0, < 9.0.0"
    }
  }

  # Configure your remote state backend (e.g., GCS) before running in shared
  # environments, or pass -backend-config at `terraform init`.
  #
  # backend "gcs" {
  #   bucket = "REPLACE_WITH_TF_STATE_BUCKET"
  #   prefix = "alloydb/example-env"
  # }
}
