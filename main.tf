# ------------------------------------------------------------------------------
# Primary Cluster & Instance
# ------------------------------------------------------------------------------

resource "google_alloydb_cluster" "primary" {
  project             = var.project_id
  cluster_id          = var.primary_cluster_id
  location            = var.primary_region
  database_version    = var.database_version
  deletion_protection = var.deletion_protection
  labels              = local.common_labels

  dynamic "network_config" {
    for_each = var.psc_enabled ? [] : [1]
    content {
      network            = var.network_id
      allocated_ip_range = var.allocated_ip_range
    }
  }

  dynamic "psc_config" {
    for_each = var.psc_enabled ? [1] : []
    content {
      psc_enabled = true
    }
  }

  dynamic "encryption_config" {
    for_each = var.primary_kms_key_name != null ? [1] : []
    content {
      kms_key_name = var.primary_kms_key_name
    }
  }

  continuous_backup_config {
    enabled              = var.continuous_backup_recovery_window_days > 0
    recovery_window_days = var.continuous_backup_recovery_window_days > 0 ? var.continuous_backup_recovery_window_days : null

    dynamic "encryption_config" {
      for_each = var.continuous_backup_recovery_window_days > 0 && var.primary_kms_key_name != null ? [1] : []
      content {
        kms_key_name = var.primary_kms_key_name
      }
    }
  }

  dynamic "maintenance_update_policy" {
    for_each = var.maintenance_window != null ? [var.maintenance_window] : []
    content {
      maintenance_windows {
        day = maintenance_update_policy.value.day
        start_time {
          hours   = maintenance_update_policy.value.hours
          minutes = 0
          seconds = 0
          nanos   = 0
        }
      }
    }
  }

  lifecycle {
    # Set the initial postgres password outside Terraform (or via write-only
    # initial_user.password_wo) so secrets never enter Terraform state.
    ignore_changes = [initial_user]

    precondition {
      condition     = var.psc_enabled || var.network_id != null
      error_message = "network_id is required when psc_enabled is false."
    }
  }
}

resource "google_alloydb_instance" "primary" {
  cluster           = google_alloydb_cluster.primary.name
  instance_id       = var.primary_instance_id
  instance_type     = "PRIMARY"
  availability_type = var.primary_availability_type
  database_flags    = var.primary_database_flags
  labels            = local.common_labels

  # Terraform PATCHes updateMask=machineConfig in place (no ForceNew) using the
  # default low-downtime update mode (never FORCE_APPLY). Both fields are set
  # together and matched via locals to avoid stale cpu_count errors on scaling.
  machine_config {
    machine_type = var.primary_machine_type
    cpu_count    = local.primary_cpu_count
  }

  client_connection_config {
    require_connectors = var.require_connectors
    ssl_config {
      ssl_mode = var.ssl_mode
    }
  }

  query_insights_config {
    query_string_length     = var.query_insights_config.query_string_length
    record_application_tags = var.query_insights_config.record_application_tags
    record_client_address   = var.query_insights_config.record_client_address
    query_plans_per_minute  = var.query_insights_config.query_plans_per_minute
  }

  dynamic "psc_instance_config" {
    for_each = var.psc_enabled ? [1] : []
    content {
      allowed_consumer_projects = var.psc_allowed_consumer_projects
    }
  }

  timeouts {
    create = "120m"
    update = "120m"
    delete = "120m"
  }

  lifecycle {
    # Uncomment for production workspaces as an extra guardrail against destroy:
    # prevent_destroy = true

    precondition {
      condition     = !startswith(var.primary_machine_type, "c4a-") || contains(var.c4a_supported_regions, var.primary_region)
      error_message = "primary_region (${var.primary_region}) is not in c4a_supported_regions for ${var.primary_machine_type}."
    }

    precondition {
      condition     = !(var.environment == "prod" && var.primary_machine_type == "c4a-highmem-1")
      error_message = "c4a-highmem-1 is for dev/test only (no ultra-fast cache, no uptime SLA). Use c4a-highmem-2-lssd or larger in prod."
    }

    precondition {
      condition     = !(var.environment == "prod" && var.primary_availability_type == "ZONAL")
      error_message = "Use availability_type = REGIONAL (HA) for production primary instances."
    }
  }
}

# ------------------------------------------------------------------------------
# Optional Read Pool Instances (Primary Cluster)
# ------------------------------------------------------------------------------

resource "google_alloydb_instance" "read_pools" {
  for_each = var.read_pools

  cluster       = google_alloydb_cluster.primary.name
  instance_id   = each.key
  instance_type = "READ_POOL"
  # Note: Do not set availability_type on READ_POOL; AlloyDB derives it from
  # node_count (1 = ZONAL, 2+ = REGIONAL).
  database_flags = each.value.database_flags
  labels         = local.common_labels

  read_pool_config {
    node_count = each.value.node_count
  }

  machine_config {
    machine_type = each.value.machine_type
    cpu_count    = try(local.machine_type_vcpus[each.value.machine_type], null)
  }

  client_connection_config {
    require_connectors = var.require_connectors
    ssl_config {
      ssl_mode = var.ssl_mode
    }
  }

  query_insights_config {
    query_string_length     = var.query_insights_config.query_string_length
    record_application_tags = var.query_insights_config.record_application_tags
    record_client_address   = var.query_insights_config.record_client_address
    query_plans_per_minute  = var.query_insights_config.query_plans_per_minute
  }

  dynamic "psc_instance_config" {
    for_each = var.psc_enabled ? [1] : []
    content {
      allowed_consumer_projects = var.psc_allowed_consumer_projects
    }
  }

  timeouts {
    create = "120m"
    update = "120m"
    delete = "120m"
  }

  depends_on = [google_alloydb_instance.primary]

  lifecycle {
    precondition {
      condition     = contains(keys(local.machine_type_vcpus), each.value.machine_type)
      error_message = "Read pool '${each.key}' uses unsupported machine_type '${each.value.machine_type}'. Use c4a-highmem-2-lssd (not c4a-highmem-2) for 2-vCPU C4A."
    }

    precondition {
      condition     = !startswith(each.value.machine_type, "c4a-") || contains(var.c4a_supported_regions, var.primary_region)
      error_message = "Read pool '${each.key}' requires C4A support in primary_region (${var.primary_region})."
    }

    precondition {
      condition     = !(var.environment == "prod" && each.value.machine_type == "c4a-highmem-1")
      error_message = "Read pool '${each.key}' cannot use c4a-highmem-1 in prod (no ultra-fast cache, no uptime SLA)."
    }
  }
}

# ------------------------------------------------------------------------------
# Optional Cross-Region DR Secondary Cluster & Instance
# ------------------------------------------------------------------------------

resource "google_alloydb_cluster" "secondary" {
  count = var.enable_secondary ? 1 : 0

  project             = var.project_id
  cluster_id          = local.secondary_cluster_id
  location            = var.secondary_region
  cluster_type        = "SECONDARY"
  deletion_protection = var.deletion_protection
  labels              = local.common_labels

  # To intentionally delete a secondary cluster and its secondary instance via
  # Terraform, set deletion_protection = false and deletion_policy = "FORCE".

  secondary_config {
    primary_cluster_name = google_alloydb_cluster.primary.name
  }

  continuous_backup_config {
    enabled = false
  }

  dynamic "network_config" {
    for_each = var.psc_enabled ? [] : [1]
    content {
      network            = local.secondary_network_id
      allocated_ip_range = var.secondary_allocated_ip_range
    }
  }

  dynamic "psc_config" {
    for_each = var.psc_enabled ? [1] : []
    content {
      psc_enabled = true
    }
  }

  dynamic "encryption_config" {
    for_each = var.secondary_kms_key_name != null ? [1] : []
    content {
      kms_key_name = var.secondary_kms_key_name
    }
  }

  depends_on = [google_alloydb_instance.primary]

  lifecycle {
    # Cross-region switchover is performed outside Terraform. If you ever run a
    # switchover, run `terraform apply -refresh-only` and update cluster_type /
    # secondary_config in HCL to match before the next normal apply.
    precondition {
      condition     = var.primary_kms_key_name == null || var.secondary_kms_key_name != null
      error_message = "secondary_kms_key_name is required when primary_kms_key_name (CMEK) is set."
    }

    precondition {
      condition     = var.psc_enabled || local.secondary_network_id != null
      error_message = "network_id (or secondary_network_id) is required when psc_enabled is false."
    }
  }
}

resource "google_alloydb_instance" "secondary" {
  count = var.enable_secondary ? 1 : 0

  cluster = google_alloydb_cluster.secondary[0].name
  # Reference the secondary cluster's cluster_type (per provider guidance) so
  # Terraform does not drift unexpectedly when the secondary is promoted.
  instance_type     = google_alloydb_cluster.secondary[0].cluster_type
  instance_id       = local.secondary_instance_id
  availability_type = var.secondary_availability_type
  database_flags    = var.secondary_database_flags
  labels            = local.common_labels

  # Updating the primary does NOT automatically update the DR secondary.
  # Mixed machine series (e.g., C4A secondary + N2 primary) are supported, so
  # you can apply secondary_machine_type first, verify replication, then update
  # primary_machine_type.
  machine_config {
    machine_type = local.secondary_machine_type
    cpu_count    = local.secondary_cpu_count
  }

  client_connection_config {
    require_connectors = var.require_connectors
    ssl_config {
      ssl_mode = var.ssl_mode
    }
  }

  query_insights_config {
    query_string_length     = var.query_insights_config.query_string_length
    record_application_tags = var.query_insights_config.record_application_tags
    record_client_address   = var.query_insights_config.record_client_address
    query_plans_per_minute  = var.query_insights_config.query_plans_per_minute
  }

  dynamic "psc_instance_config" {
    for_each = var.psc_enabled ? [1] : []
    content {
      allowed_consumer_projects = var.psc_allowed_consumer_projects
    }
  }

  timeouts {
    create = "120m"
    update = "120m"
    delete = "120m"
  }

  lifecycle {
    # instance_type is ForceNew; keep ignore_changes on the INSTANCE resource so
    # promoting the secondary cluster to PRIMARY does not trigger replacement.
    ignore_changes = [instance_type]

    # Uncomment for production workspaces:
    # prevent_destroy = true

    precondition {
      condition     = !startswith(local.secondary_machine_type, "c4a-") || contains(var.c4a_supported_regions, var.secondary_region)
      error_message = "secondary_region (${var.secondary_region}) is not in c4a_supported_regions for ${local.secondary_machine_type}."
    }

    precondition {
      condition     = !(var.environment == "prod" && local.secondary_machine_type == "c4a-highmem-1")
      error_message = "c4a-highmem-1 is not allowed for production secondary instances."
    }
  }
}
