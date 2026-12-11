# Incident & Data Recovery Runbook

This runbook defines triage, containment, root-cause verification, and backfill procedures when automated data quality checks or scheduled pipeline runs fail.

---

## 1. Severity Levels & SLAs

| Severity | Trigger Condition | Dashboard Impact | Target Response |
| :--- | :--- | :--- | :--- |
| **SEV-1 (Critical)** | `mrr_net_change_reconciliation_mismatch` or `null_or_duplicate_stg_event_id` fails | Mart publish halted; stakeholders see last known good snapshot with stale-data banner | Within 1 hour |
| **SEV-2 (High)** | `orphan_account_in_ledger` or `orphan_plan_in_ledger` fails | Affected rows blocked from mart promotion until dimension sync completes | Within 4 hours |
| **SEV-3 (Warning)** | Freshness SLA exceeded (`latest event_ts_utc > 24 hours`) | Reporting remains online with freshness warning timestamp | Next business morning |

---

## 2. Failure Scenarios & Resolution Playbooks

### Scenario A: Duplicate or Null `event_id` (`null_or_duplicate_stg_event_id`)
- **Likely Cause:** Upstream webhook gateway emitted malformed payloads without `event_id`, or custom staging filter was bypassed.
- **Triage Steps:**
  1. Inspect offending raw records:
     ```sql
     SELECT *
     FROM raw.billing_webhook_events
     WHERE event_id IS NULL
        OR account_id IS NULL;
     ```
  2. Check for duplicate `event_id` values surviving staging:
     ```sql
     SELECT event_id, COUNT(*) AS row_count
     FROM staging.stg_billing_events
     GROUP BY 1
     HAVING COUNT(*) > 1;
     ```
- **Recovery Action:**
  - Quarantine null-key rows to an audit table (`audit.quarantine_billing_events`), notify the upstream billing producer with sample payload IDs, and re-run `scripts/run_pipeline_and_dq.py`.

---

### Scenario B: Orphan Foreign Keys (`orphan_account_in_ledger` / `orphan_plan_in_ledger`)
- **Likely Cause:** Billing webhook arrived before the nightly CRM account or product catalog sync completed (late-arriving dimension).
- **Triage Steps:**
  1. Identify missing dimension keys:
     ```sql
     SELECT DISTINCT f.account_id, MIN(f.event_ts_utc) AS first_seen_utc
     FROM analytics.fct_subscription_ledger f
     LEFT JOIN analytics.dim_customer d
       ON f.account_id = d.account_id
     WHERE d.account_id IS NULL
     GROUP BY 1;
     ```
- **Recovery Action:**
  1. Trigger an incremental CRM/catalog extraction for the missing `account_id` or `plan_id` records.
  2. Re-run `dim_customer` / `dim_subscription_plan`, followed by `fct_subscription_ledger` and all data quality gates.

---

### Scenario C: Ledger-to-Mart Reconciliation Mismatch (`mrr_net_change_reconciliation_mismatch`)
- **Likely Cause:** Unmapped `event_type` value (missing from `seeds.event_type_classification`), sign inversion, or partial partition load.
- **Triage Steps:**
  1. Check for unmapped `event_type` values:
     ```sql
     SELECT DISTINCT e.event_type
     FROM staging.stg_billing_events e
     LEFT JOIN seeds.event_type_classification c
       ON e.event_type = c.event_type
     WHERE c.event_type IS NULL;
     ```
  2. Isolate the exact `month_bucket` where ledger net movement diverges from `ending_mrr_usd - beginning_mrr_usd`.
- **Recovery Action:**
  1. Update `data/seeds/seed_event_type_classification.csv` if a new valid event type was introduced, or re-extract the corrupted date partition.
  2. Execute a deterministic rebuild of the affected partition and verify `violations = 0` across all DQ checks before unblocking BI refreshes.

---

## 3. Standard Partition Backfill Procedure

When historical corrections or late-arriving billing adjustments require backfilling a specific date range (`YYYY-MM-01` through `YYYY-MM-31`):

1. **Snapshot Current State:** Back up current mart table counts and monthly MRR totals for comparison.
2. **Reload Affected Raw Partition:** Ingest corrected source records for the target `period_start_date` window into `raw.billing_webhook_events`.
3. **Rebuild Downstream Layers:** Run staging deduplication, core fact/dimension models, and mart aggregations.
4. **Verify Reconciliation:** Confirm `0` DQ violations and document the delta in the release/incident log with sign-off from RevOps/Finance if historical closed months changed.