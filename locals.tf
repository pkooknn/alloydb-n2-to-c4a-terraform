locals {
  # Verified AlloyDB machine types and matching vCPU counts (N2, C4A, C4).
  # Deriving cpu_count from machine_type prevents mismatches when Terraform
  # PATCHes the full `machineConfig` block.
  machine_type_vcpus = {
    # N2 (Intel x86 Ice Lake)
    "n2-highmem-2"   = 2
    "n2-highmem-4"   = 4
    "n2-highmem-8"   = 8
    "n2-highmem-16"  = 16
    "n2-highmem-32"  = 32
    "n2-highmem-64"  = 64
    "n2-highmem-96"  = 96
    "n2-highmem-128" = 128

    # C4A (Google Axion Arm64)
    # Note: c4a-highmem-2 (without -lssd) is NOT valid in AlloyDB.
    # c4a-highmem-1 has no ultra-fast cache and no uptime SLA (dev/test only).
    "c4a-highmem-1"       = 1
    "c4a-highmem-2-lssd"  = 2
    "c4a-highmem-4-lssd"  = 4
    "c4a-highmem-8-lssd"  = 8
    "c4a-highmem-16-lssd" = 16
    "c4a-highmem-32-lssd" = 32
    "c4a-highmem-48-lssd" = 48
    "c4a-highmem-64-lssd" = 64
    "c4a-highmem-72-lssd" = 72

    # C4 (Intel x86 Granite Rapids) — starts at 4 vCPUs (32 GB RAM)
    "c4-highmem-4-lssd"   = 4
    "c4-highmem-8-lssd"   = 8
    "c4-highmem-16-lssd"  = 16
    "c4-highmem-24-lssd"  = 24
    "c4-highmem-32-lssd"  = 32
    "c4-highmem-48-lssd"  = 48
    "c4-highmem-96-lssd"  = 96
    "c4-highmem-144-lssd" = 144
    "c4-highmem-192-lssd" = 192
    "c4-highmem-288-lssd" = 288
  }

  primary_cpu_count = local.machine_type_vcpus[var.primary_machine_type]

  secondary_machine_type = coalesce(var.secondary_machine_type, var.primary_machine_type)
  secondary_cpu_count    = local.machine_type_vcpus[local.secondary_machine_type]
  secondary_cluster_id   = coalesce(var.secondary_cluster_id, "${var.primary_cluster_id}-dr")
  secondary_instance_id  = coalesce(var.secondary_instance_id, "${var.primary_instance_id}-dr")
  secondary_network_id   = var.secondary_network_id != null ? var.secondary_network_id : var.network_id

  common_labels = merge(
    {
      managed_by  = "terraform"
      environment = var.environment
    },
    var.labels,
  )
}
