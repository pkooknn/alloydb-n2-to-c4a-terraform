# AlloyDB for PostgreSQL: N2 to C4A (Axion) In-Place Migration — Terraform & Runbook

This package provides:

1. A **minimal in-place diff reference** (`examples/existing-cluster-diff.tf.example`) for teams updating existing Terraform-managed AlloyDB instances (or importing unmanaged ones).
2. A **clean, reusable reference stack** (`main.tf`, `variables.tf`, `locals.tf`, `outputs.tf`) with built-in guardrails for migrating `n2-highmem-2` to `c4a-highmem-2-lssd` across environments (`dev`, `stage`, `uat`, `test`, `prod`), including optional read pools and cross-region DR (`us-central1` → `us-east4`).

> **Important:** To switch an existing N2 instance to C4A, always update `machine_config.machine_type` **in place**. Do **not** delete the N2 instance and recreate a C4A instance in the same cluster.

---

## Key Machine-Series Facts (C4A vs. C4)

| Series | Architecture | Smallest 2+ vCPU Shape | vCPU / RAM | Notes |
| --- | --- | --- | --- | --- |
| **N2** (current) | Intel x86 (Ice Lake) | `n2-highmem-2` | 2 vCPUs / 16 GB | Default for ≥ 2 vCPUs if only `cpu_count` is passed. |
| **C4A** (target) | Google Axion (Arm64) | `c4a-highmem-2-lssd` | 2 vCPUs / 16 GB | 1:1 vCPU/RAM match; includes Titanium SSD–backed ultra-fast cache. `c4a-highmem-2` (without `-lssd`) is **not** valid. `c4a-highmem-1` (1 vCPU / 8 GB) is dev/test only (no ultra-fast cache, no uptime SLA). 1 vCPU = 1 full physical core (no SMT). |
| **C4** (alternative) | Intel x86 (Granite Rapids) | `c4-highmem-4-lssd` | 4 vCPUs / 32 GB | Starts at 4 vCPUs (2× compute size) and uses a separate AlloyDB pricing section from N2/C4A—verify current C4 regional rates and availability before choosing. |

- **Regional support:** Both `us-central1` and `us-east4` support AlloyDB C4A.
- **Pricing & CUDs:** On AlloyDB's pricing page, N2 and C4A share the same compute rate table (for example, `us-central1` on-demand is `$0.06608/vCPU-hr` and `$0.0112/GiB-hr` per node; check the pricing page for `us-east4` and remember `REGIONAL` HA instances run 2 nodes—active + standby). AlloyDB CUDs are spend-based (25% 1-year / 52% 3-year) and apply automatically across regions and projects **within the same Cloud Billing account** to eligible vCPU and memory SKUs (not storage, backups, or network transfer). Confirm C4A SKUs on the AlloyDB CUD Eligible SKUs list.

---

## Prerequisites & Pre-Flight Checklist

- [ ] **Terraform & provider versions:** Terraform `>= 1.5.0` and `hashicorp/google >= 6.41.0` (`machine_type` was added in `v6.31.0`; `v8.x` adds automatic retries on concurrent instance updates).
- [ ] **No manual drift:** Avoid editing `machine_type` via Console or `gcloud` on Terraform-managed instances. Do **not** use `--update-mode=FORCE_APPLY` on machine-family changes in any environment.
- [ ] **Latest system software version:** Confirm clusters aren't held back by restrictive maintenance windows or deny periods, as newer AlloyDB features require the latest system software version.
- [ ] **Cluster & instance health (`READY`, not `MAINTENANCE`):**
  ```bash
  gcloud alloydb clusters describe CLUSTER_ID \
    --region=us-central1 \
    --project=PROJECT_ID \
    --format="value(state,reconciling)"

  gcloud alloydb instances describe INSTANCE_ID \
    --cluster=CLUSTER_ID \
    --region=us-central1 \
    --project=PROJECT_ID \
    --format="value(state,reconciling,machineConfig.machineType,machineConfig.cpuCount)"
  ```
- [ ] **DR replication health (prod):** Repeat the check on the `us-east4` secondary cluster/instance, and confirm in **System Insights** that replication status is **streaming** with low/zero replication lag.
- [ ] **No overlapping maintenance window & recent backup:** Confirm continuous backup (PITR) is healthy (and optionally take an on-demand backup before updating `prod`).
- [ ] **Application retry readiness:** Confirm client connection pools automatically reconnect and retry idempotent operations across a brief (`< 1s`) connection drop on the primary (and momentary interruption on any in-place read pool series change).
- [ ] **Extension & flag review:** All supported AlloyDB extensions are available on every AlloyDB instance, so no SQL or app code changes are typically required. If you use `oracle_fdw`, note that N2 uses the Oracle 21c client (known BLOB issue) while C4A uses the Oracle 19c client—test explicitly in non-prod. Also verify any workload-critical extensions (e.g., `plv8`, `postgis`, `vector`, FDWs) and custom `database_flags` in `dev`/`stage`.
- [ ] **Baseline snapshot:** Capture a baseline in **Query Insights** and **System Insights** (latency, CPU, available memory, buffer cache hit ratio, and **Ultra-fast cache hit rate**) before changing the machine type. You can also compare performance snapshots directly in AlloyDB.

---

## Usage (Reference Stack)

1. Copy the matching template from `environments/`:
   ```bash
   cp environments/dev.tfvars.example environments/dev.tfvars
   ```
2. Replace `REPLACE_WITH_*` placeholders (and configure your remote GCS backend in `versions.tf` or via `-backend-config`).
3. Validate and plan:
   ```bash
   terraform init
   terraform fmt -check
   terraform validate
   terraform plan -var-file="environments/dev.tfvars" -out=tfplan
   ```
4. **Verify the plan is strictly in-place:** Confirm `google_alloydb_instance` shows `~ update in-place` (and `0 to destroy`). Never apply if Terraform plans a `-/+` replacement.
5. Apply:
   ```bash
   terraform apply tfplan
   ```

> **If you already have Terraform for your clusters:** Do **not** deploy a duplicate cluster with `main.tf`. Apply the minimal `machine_config` change shown in `examples/existing-cluster-diff.tf.example` directly to your existing Terraform repo.

---

## Rollout Order & Expected Impact

Promote one environment at a time (e.g., `dev` → `stage` → `uat` → `test` → `prod`), validating between stages.

### Production with Cross-Region DR (`us-central1` primary + `us-east4` secondary)

Updating the primary does **not** automatically update the secondary. Because AlloyDB supports mixed machine series between primary and secondary clusters, stage the change:

1. **DR secondary first (`us-east4`):** Set `secondary_machine_type = "c4a-highmem-2-lssd"` while leaving `primary_machine_type = "n2-highmem-2"`. Plan, apply, and verify replication remains streaming with healthy lag.
2. **Read pools (if any):**
   - *In-place:* Changing a read pool's machine series replaces its nodes with C4A nodes, switches traffic (preserving the IP), and removes the N2 nodes. Expect **slight downtime and a momentary interruption to active client connections**.
   - *Zero-downtime alternative:* Add a separate C4A read pool entry in `read_pools`, benchmark and shift read traffic to it, then remove the original N2 read pool.
3. **Primary (`us-central1`):** Schedule an off-peak **30–60 minute change window**. Update `primary_machine_type = "c4a-highmem-2-lssd"`. For `REGIONAL` (HA) instances, AlloyDB updates the standby to match automatically.

### Timing, Downtime & Cache Warming

- **Operation duration:** Standard non-disruptive updates use `PATCH` without `FORCE_APPLY`. The overall operation **can extend beyond 15 minutes** (Terraform's update timeout is set to `120m`).
- **Cutover downtime:** Typically **< 1 second** on the primary instance (momentary connection drop).
- **Post-cutover cache warming:** For user-initiated updates, AlloyDB pre-warms replacement caches for **up to 5 minutes**. If caches are not completely filled before cutover, expect a brief temporary dip in latency/performance while warming finishes.
- **Capacity constraints:** Even with sufficient project quota, an update can fail if a region/zone temporarily lacks physical C4A capacity (Compute Engine reservations do not apply to AlloyDB). If apply fails, confirm the running instance remains `READY` and `reconciling = false`, retry off-peak with backoff, or revert the `.tfvars` change.

### Rollback

Revert `primary_machine_type` (and `secondary_machine_type` / `read_pools` if desired) to `"n2-highmem-2"`, run `terraform plan` to confirm an in-place update (`0 to destroy`), and apply. Note that rollback performs another in-place swap (15+ minutes total, brief `< 1s` cutover drop, and cache re-warming).

---

## Post-Migration Validation

1. Confirm effective machine type and `READY` state via `terraform output` and `gcloud alloydb instances describe`.
2. In `dev`, inspect usable **Ultra-fast cache size** and **Ultra-fast cache hit rate** in System Insights (note: a `0` hit rate means either no workload is running or reads are served entirely from the PostgreSQL buffer cache).
3. Compare query latency, CPU, and memory against your pre-migration baseline in **Query Insights** and **System Insights** (note: Advanced Query Insights is not supported on secondary clusters).
4. On `prod`, verify `us-east4` secondary replication status (`streaming`) and lag, and verify client apps remained connected/healthy across cutover.

---

## Built-In Safety Guardrails in This Stack

- **Auto-matched `cpu_count`:** `locals.tf` maps each `machine_type` to its exact `cpu_count` so future scaling (e.g., `2` → `4` vCPUs) cannot send a stale `cpu_count` in `updateMask=machineConfig`.
- **Shape allowlist:** Blocks invalid names such as `c4a-highmem-2` (missing `-lssd`).
- **C4A region guard:** Blocks `c4a-*` in regions outside `var.c4a_supported_regions` (updateable as new regions launch).
- **Production guards:** Blocks `c4a-highmem-1` and `ZONAL` availability when `environment == "prod"`.
- **Secondary promotion safety:** `google_alloydb_instance.secondary` references `google_alloydb_cluster.secondary[0].cluster_type` with `lifecycle { ignore_changes = [instance_type] }` so promoting DR does not trigger replacement.
- **No secrets in Terraform:** `initial_user` is ignored in `lifecycle` so database passwords are never stored in plain-text state (set passwords out of band or via write-only `password_wo`).

---

## Validation Summary

Validated on **December 16, 2026** with **Terraform `v1.17.3`** and **`hashicorp/google v8.12.0`** using this stack as committed (no changes to `.tf` files):

### Offline & Mock Checks
- `terraform fmt -check -diff` across all `.tf` files and the 5 `environments/*.tfvars.example` templates: passed (0 diffs).
- `terraform init -backend=false` and `terraform validate`: valid (0 errors, 0 warnings).
- `terraform test` (with `mock_provider "google" {}`): **11/11** validation tests passed (including rejecting `c4a-highmem-2` without `-lssd`, `c4a-highmem-1` in `prod`, `ZONAL` in `prod`, unsupported C4A regions, CMEK without a secondary key, invalid read-pool shapes, and `> 20` total read-pool nodes), plus **5/5** environment `.tfvars.example` smoke plans passed.

### Live Sandbox Test (`n2-highmem-2` → `c4a-highmem-2-lssd`)
- **Topology:** Single-region `us-central1`, `ZONAL` (1-node) primary instance, PSC enabled, `POSTGRES_18`, `deletion_protection = false`, no read pools or DR secondary.
- **Baseline create:** `Plan: 2 to add, 0 to change, 0 to destroy.` Cluster created in 1.6s (12s reported by Terraform); `n2-highmem-2` primary reached `READY` in 6m 29s (6m 33s reported by Terraform).
- **Upgrade plan:** Changing only `primary_machine_type` from `"n2-highmem-2"` to `"c4a-highmem-2-lssd"` produced strictly an in-place update (`Plan: 0 to add, 1 to change, 0 to destroy.`; cluster `no-op`).
- **Upgrade apply & API audit log:** Completed with zero errors in **12m 42s** (empty `ZONAL` instance; `REGIONAL` HA and active workloads with cache pre-warming can still exceed 15 minutes). Cloud Audit Logs confirmed a call to `google.cloud.alloydb.v1.AlloyDBAdmin.UpdateInstance` sending both `machine_type: "c4a-highmem-2-lssd"` and `cpu_count: 2` with `update_mask.paths = ["machine_config"]` and no `update_policy` / `FORCE_APPLY`.
- **In-place verification & drift:** Cluster UID, instance UID, `createTime`, PSC DNS name, and PSC service attachment link all remained unchanged. A follow-up `terraform plan` reported `No changes. Your infrastructure matches the configuration.`

> **Scope note:** Not exercised in the live sandbox run above: cross-region DR secondary (`us-east4`), read-pool series swaps, PSA networking, CMEK, `REGIONAL` (HA) cutover timing under active load, and client connection-pool retry behavior. Validate those in your own non-production environments before promoting to `prod`.

---

## Public References

- Choose an AlloyDB machine type: https://docs.cloud.google.com/alloydb/docs/choose-machine-type
- Create a cluster and primary instance (C4A considerations & regions): https://docs.cloud.google.com/alloydb/docs/cluster-create
- Scale an instance: https://docs.cloud.google.com/alloydb/docs/instance-read-pool-scale
- Troubleshoot AlloyDB maintenance (durations, `<1s` cutover, cache warming): https://docs.cloud.google.com/alloydb/docs/troubleshoot/troubleshoot-alloydb-maintenance
- Work with cross-region replication: https://docs.cloud.google.com/alloydb/docs/cross-region-replication/work-with-cross-region-replication
- Supported database extensions: https://docs.cloud.google.com/alloydb/docs/reference/extensions
- AlloyDB pricing: https://docs.cloud.google.com/alloydb/pricing
- AlloyDB Committed Use Discounts (CUDs): https://docs.cloud.google.com/alloydb/cud
- Query Insights: https://docs.cloud.google.com/alloydb/docs/using-query-insights
- Monitor instances (System Insights): https://docs.cloud.google.com/alloydb/docs/monitor-instance
- System Insights metrics reference: https://docs.cloud.google.com/alloydb/docs/reference/system-insights-metrics
- Compare performance snapshots: https://docs.cloud.google.com/alloydb/docs/optimize-database-performance-compare-snapshots
- Terraform `google_alloydb_instance` resource: https://registry.terraform.io/providers/hashicorp/google/latest/docs/resources/alloydb_instance
- Terraform `google_alloydb_cluster` resource: https://registry.terraform.io/providers/hashicorp/google/latest/docs/resources/alloydb_cluster
