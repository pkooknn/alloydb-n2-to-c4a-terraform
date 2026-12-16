variable "project_id" {
  description = "GCP project ID hosting the AlloyDB cluster(s)."
  type        = string
}

variable "environment" {
  description = "Deployment environment name."
  type        = string

  validation {
    condition     = contains(["dev", "test", "stage", "uat", "prod"], var.environment)
    error_message = "environment must be one of: dev, test, stage, uat, prod."
  }
}

variable "labels" {
  description = "Additional labels merged onto all AlloyDB clusters and instances."
  type        = map(string)
  default     = {}
}

# ------------------------------------------------------------------------------
# Cluster & Networking
# ------------------------------------------------------------------------------

variable "primary_region" {
  description = "GCP region for the primary AlloyDB cluster."
  type        = string
  default     = "us-central1"
}

variable "primary_cluster_id" {
  description = "Resource ID of the primary AlloyDB cluster."
  type        = string
}

variable "primary_instance_id" {
  description = "Resource ID of the primary AlloyDB instance."
  type        = string
}

variable "database_version" {
  description = "PostgreSQL major version (e.g., POSTGRES_15, POSTGRES_16, POSTGRES_17, POSTGRES_18). Leave null when unset to use the AlloyDB default."
  type        = string
  default     = null
}

variable "deletion_protection" {
  description = "Prevent Terraform from destroying AlloyDB clusters. Keep true for shared and production environments."
  type        = bool
  default     = true
}

variable "psc_enabled" {
  description = "Use Private Service Connect (PSC) instead of Private Services Access (PSA) VPC peering."
  type        = bool
  default     = false
}

variable "network_id" {
  description = "Full VPC network resource link for PSA (e.g., projects/<project-number-or-id>/global/networks/<vpc>). Required when psc_enabled is false."
  type        = string
  default     = null
}

variable "allocated_ip_range" {
  description = "Optional existing PSA allocated IP range name for the primary cluster."
  type        = string
  default     = null
}

variable "psc_allowed_consumer_projects" {
  description = "List of consumer GCP project numbers allowed to connect via PSC (used when psc_enabled is true)."
  type        = list(string)
  default     = []
}

variable "primary_kms_key_name" {
  description = "Optional regional Cloud KMS key resource name for CMEK on the primary cluster."
  type        = string
  default     = null
}

variable "maintenance_window" {
  description = "Optional preferred weekly maintenance window (UTC, 1-hour start window)."
  type = object({
    day   = string
    hours = number
  })
  default = null
}

variable "continuous_backup_recovery_window_days" {
  description = "PITR recovery window in days for the primary cluster (1-35; set to 0 to disable)."
  type        = number
  default     = 14

  validation {
    condition     = var.continuous_backup_recovery_window_days >= 0 && var.continuous_backup_recovery_window_days <= 35
    error_message = "continuous_backup_recovery_window_days must be between 0 (disabled) and 35."
  }
}

# ------------------------------------------------------------------------------
# Primary Instance Sizing & Behavior
# ------------------------------------------------------------------------------

variable "primary_machine_type" {
  description = "AlloyDB machine type for the primary instance (e.g., n2-highmem-2, c4a-highmem-2-lssd)."
  type        = string
  default     = "c4a-highmem-2-lssd"

  validation {
    condition = contains([
      "n2-highmem-2", "n2-highmem-4", "n2-highmem-8", "n2-highmem-16",
      "n2-highmem-32", "n2-highmem-64", "n2-highmem-96", "n2-highmem-128",
      "c4a-highmem-1", "c4a-highmem-2-lssd", "c4a-highmem-4-lssd", "c4a-highmem-8-lssd",
      "c4a-highmem-16-lssd", "c4a-highmem-32-lssd", "c4a-highmem-48-lssd",
      "c4a-highmem-64-lssd", "c4a-highmem-72-lssd",
      "c4-highmem-4-lssd", "c4-highmem-8-lssd", "c4-highmem-16-lssd",
      "c4-highmem-24-lssd", "c4-highmem-32-lssd", "c4-highmem-48-lssd",
      "c4-highmem-96-lssd", "c4-highmem-144-lssd", "c4-highmem-192-lssd",
      "c4-highmem-288-lssd",
    ], var.primary_machine_type)
    error_message = "Unsupported AlloyDB machine_type. Note: c4a-highmem-2 (without -lssd) is invalid; use c4a-highmem-2-lssd for the 2-vCPU C4A match, or c4-highmem-4-lssd+ for C4."
  }
}

variable "primary_availability_type" {
  description = "Availability type for the primary instance: REGIONAL (HA, 2 nodes) or ZONAL (basic, 1 node)."
  type        = string
  default     = "REGIONAL"

  validation {
    condition     = contains(["REGIONAL", "ZONAL"], var.primary_availability_type)
    error_message = "primary_availability_type must be REGIONAL or ZONAL."
  }
}

variable "c4a_supported_regions" {
  description = "Regions supporting AlloyDB C4A (Axion). Update this list if Google Cloud expands C4A regional coverage."
  type        = set(string)
  default = [
    "asia-east1",
    "asia-southeast1",
    "europe-west1",
    "europe-west2",
    "europe-west3",
    "europe-west4",
    "us-central1",
    "us-east1",
    "us-east4",
  ]
}

variable "primary_database_flags" {
  description = "PostgreSQL database flags applied to the primary instance. Leave null to keep existing/default flags unchanged."
  type        = map(string)
  default     = null
}

variable "require_connectors" {
  description = "Require AlloyDB Auth Proxy or language connectors for client connections."
  type        = bool
  default     = false
}

variable "ssl_mode" {
  description = "Client-server SSL mode: ENCRYPTED_ONLY or ALLOW_UNENCRYPTED_AND_ENCRYPTED."
  type        = string
  default     = "ENCRYPTED_ONLY"

  validation {
    condition     = contains(["ENCRYPTED_ONLY", "ALLOW_UNENCRYPTED_AND_ENCRYPTED"], var.ssl_mode)
    error_message = "ssl_mode must be ENCRYPTED_ONLY or ALLOW_UNENCRYPTED_AND_ENCRYPTED."
  }
}

variable "query_insights_config" {
  description = "Optional Query Insights settings for instances."
  type = object({
    query_string_length     = optional(number, 1024)
    record_application_tags = optional(bool, true)
    record_client_address   = optional(bool, false)
    query_plans_per_minute  = optional(number, 5)
  })
  default = {}
}

# ------------------------------------------------------------------------------
# Optional Read Pool Instances (Primary Cluster)
# ------------------------------------------------------------------------------

variable "read_pools" {
  description = <<-EOT
    Map of read pool instances keyed by instance_id.
    Tip: AlloyDB supports mixed machine series across primary and read pools.
    To benchmark C4A reads with zero interruption to an existing N2 read pool,
    add a second C4A read pool entry here, shift read traffic, then remove the old pool.
    Changing an existing read pool's machine series in place replaces its nodes
    and causes a momentary interruption to active connections (IP stays the same).
  EOT
  type = map(object({
    node_count     = number
    machine_type   = string
    database_flags = optional(map(string), null)
  }))
  default = {}

  validation {
    condition     = alltrue([for rp in values(var.read_pools) : rp.node_count >= 1 && rp.node_count <= 20])
    error_message = "Each read pool node_count must be between 1 and 20."
  }

  validation {
    condition     = length(var.read_pools) == 0 ? true : sum([for rp in values(var.read_pools) : rp.node_count]) <= 20
    error_message = "Total nodes across all read pool instances in a single cluster cannot exceed 20."
  }
}

# ------------------------------------------------------------------------------
# Optional Cross-Region DR Secondary Cluster & Instance
# ------------------------------------------------------------------------------

variable "enable_secondary" {
  description = "Deploy a cross-region DR secondary cluster and instance."
  type        = bool
  default     = false
}

variable "secondary_region" {
  description = "GCP region for the DR secondary AlloyDB cluster."
  type        = string
  default     = "us-east4"
}

variable "secondary_cluster_id" {
  description = "Resource ID of the secondary AlloyDB cluster. Defaults to <primary_cluster_id>-dr."
  type        = string
  default     = null
}

variable "secondary_instance_id" {
  description = "Resource ID of the secondary AlloyDB instance. Defaults to <primary_instance_id>-dr."
  type        = string
  default     = null
}

variable "secondary_machine_type" {
  description = "Machine type for the DR secondary instance. Defaults to primary_machine_type; set explicitly to stage DR cutover before updating the primary."
  type        = string
  default     = null

  validation {
    condition = var.secondary_machine_type == null || contains([
      "n2-highmem-2", "n2-highmem-4", "n2-highmem-8", "n2-highmem-16",
      "n2-highmem-32", "n2-highmem-64", "n2-highmem-96", "n2-highmem-128",
      "c4a-highmem-1", "c4a-highmem-2-lssd", "c4a-highmem-4-lssd", "c4a-highmem-8-lssd",
      "c4a-highmem-16-lssd", "c4a-highmem-32-lssd", "c4a-highmem-48-lssd",
      "c4a-highmem-64-lssd", "c4a-highmem-72-lssd",
      "c4-highmem-4-lssd", "c4-highmem-8-lssd", "c4-highmem-16-lssd",
      "c4-highmem-24-lssd", "c4-highmem-32-lssd", "c4-highmem-48-lssd",
      "c4-highmem-96-lssd", "c4-highmem-144-lssd", "c4-highmem-192-lssd",
      "c4-highmem-288-lssd",
    ], coalesce(var.secondary_machine_type, "n2-highmem-2"))
    error_message = "Unsupported AlloyDB secondary_machine_type. Note: c4a-highmem-2 is invalid; use c4a-highmem-2-lssd."
  }
}

variable "secondary_availability_type" {
  description = "Availability type for the DR secondary instance: REGIONAL (HA) or ZONAL."
  type        = string
  default     = "REGIONAL"

  validation {
    condition     = contains(["REGIONAL", "ZONAL"], var.secondary_availability_type)
    error_message = "secondary_availability_type must be REGIONAL or ZONAL."
  }
}

variable "secondary_network_id" {
  description = "Optional VPC network resource link for the secondary cluster (PSA). Defaults to network_id."
  type        = string
  default     = null
}

variable "secondary_allocated_ip_range" {
  description = "Optional existing PSA allocated IP range name for the secondary cluster."
  type        = string
  default     = null
}

variable "secondary_kms_key_name" {
  description = "Regional Cloud KMS key resource name in secondary_region. Required if primary_kms_key_name is set."
  type        = string
  default     = null
}

variable "secondary_database_flags" {
  description = "PostgreSQL database flags applied to the secondary instance. Leave null to keep existing/default flags unchanged."
  type        = map(string)
  default     = null
}
