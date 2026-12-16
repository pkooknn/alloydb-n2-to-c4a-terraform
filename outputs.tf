output "primary_cluster_name" {
  description = "Full resource name of the primary AlloyDB cluster."
  value       = google_alloydb_cluster.primary.name
}

output "primary_instance" {
  description = "Primary AlloyDB instance endpoint and machine configuration."
  value = {
    name              = google_alloydb_instance.primary.name
    ip_address        = google_alloydb_instance.primary.ip_address
    psc_dns_name      = try(google_alloydb_instance.primary.psc_instance_config[0].psc_dns_name, null)
    availability_type = google_alloydb_instance.primary.availability_type
    machine_type      = google_alloydb_instance.primary.machine_config[0].machine_type
    cpu_count         = google_alloydb_instance.primary.machine_config[0].cpu_count
    state             = google_alloydb_instance.primary.state
  }
}

output "read_pools" {
  description = "Read pool endpoints and machine configurations keyed by instance_id."
  value = {
    for k, inst in google_alloydb_instance.read_pools : k => {
      name         = inst.name
      ip_address   = inst.ip_address
      psc_dns_name = try(inst.psc_instance_config[0].psc_dns_name, null)
      node_count   = inst.read_pool_config[0].node_count
      machine_type = inst.machine_config[0].machine_type
      cpu_count    = inst.machine_config[0].cpu_count
      state        = inst.state
    }
  }
}

output "secondary_cluster_name" {
  description = "Full resource name of the DR secondary AlloyDB cluster (null if disabled)."
  value       = var.enable_secondary ? google_alloydb_cluster.secondary[0].name : null
}

output "secondary_instance" {
  description = "DR secondary AlloyDB instance endpoint and machine configuration (null if disabled)."
  value = var.enable_secondary ? {
    name              = google_alloydb_instance.secondary[0].name
    ip_address        = google_alloydb_instance.secondary[0].ip_address
    psc_dns_name      = try(google_alloydb_instance.secondary[0].psc_instance_config[0].psc_dns_name, null)
    availability_type = google_alloydb_instance.secondary[0].availability_type
    machine_type      = google_alloydb_instance.secondary[0].machine_config[0].machine_type
    cpu_count         = google_alloydb_instance.secondary[0].machine_config[0].cpu_count
    state             = google_alloydb_instance.secondary[0].state
  } : null
}
