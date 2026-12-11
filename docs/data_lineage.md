# End-to-End Data Lineage

This document maps how raw billing, CRM, and subscription plan records flow through staging, core dimensional/ledger tables, reporting marts, and BI/Excel outputs.

---

## 1. Source-to-Target Lineage Matrix

| Target Table / View | Source Objects | Grain | Key Transformations & Business Rules |
| :--- | :--- | :--- | :--- |
| `staging.stg_billing_events` | `raw.billing_webhook_events` | 1 row per `event_id` | Trims string IDs; normalizes `event_type` to lowercase; casts timestamps to `TIMESTAMP` (UTC) and amounts to `DECIMAL(18,2)`; filters null/blank `event_id` or `account_id`; deduplicates retries via `ROW_NUMBER()` ordered by `_ingested_at DESC, event_timestamp DESC`. |
| `staging.stg_crm_accounts` | `raw.crm_accounts` | 1 row per `account_id` | Trims IDs/names; defaults blank `segment` or `region` to `'Unassigned'`; normalizes `created_at` to `TIMESTAMP` (UTC); deduplicates by `account_id`. |
| `staging.stg_subscription_plans` | `raw.subscription_plans` | 1 row per `plan_id` | Trims `plan_id` and `plan_name`; casts `tier_rank` to `INTEGER` and `base_monthly_usd` to `DECIMAL(18,2)`. |
| `analytics.dim_customer` | `staging.stg_crm_accounts` | SCD Type 2 version per `account_id` + `effective_from_utc` | Computes `effective_to_utc` via `LEAD(created_at_utc)`; generates deterministic `customer_sk` (`MD5(account_id || '|' || effective_from_utc)`); sets `is_current` where `effective_to_utc IS NULL`. |
| `analytics.dim_subscription_plan` | `staging.stg_subscription_plans` | 1 current version per `plan_id` | Generates deterministic `plan_sk` (`MD5(plan_id || '|v1')`) and sets `is_current = TRUE`. |
| `analytics.fct_subscription_ledger` | `staging.stg_billing_events`, `analytics.dim_customer`, `analytics.dim_subscription_plan`, `seeds.event_type_classification` | 1 immutable event per `event_id` | Resolves `customer_sk` on point-in-time `effective_from_utc <= event_ts_utc < effective_to_utc`; maps `event_type` to `bridge_category` (`'Unclassified'` if unmapped); derives `month_bucket` (`DATE_TRUNC('month', period_start_date)`). |
| `analytics.fct_daily_account_health` | `analytics.fct_subscription_ledger`, `analytics.dim_customer` | 1 row per `account_id` + `metric_date` | Builds daily spine from account start date; carries forward active plan (`LAST_VALUE(... IGNORE NULLS)`), cumulative MRR, and cumulative events; classifies `account_status` (`Active`, `Churned`, `Prospect`). |
| `analytics.mart_monthly_mrr_bridge` | `analytics.fct_subscription_ledger`, `analytics.dim_customer` | 1 row per `month_bucket` | Aggregates monthly `New`, `Expansion`, `Reactivation`, `Contraction`, and `Churn` MRR per account; computes running `beginning_mrr_usd`, `ending_mrr_usd`, and `ending_arr_usd` (`ending_mrr_usd * 12`). |
| `analytics.mart_net_dollar_retention` | `analytics.fct_subscription_ledger`, `analytics.dim_customer` | 1 row per `cohort_month` + `segment` + `region` | Calculates running MRR per account/month, compares `current_mrr_usd` against `LAG(current_mrr_usd, 12)` for accounts with baseline MRR greater than 0, and outputs NDR % and GRR %. |
| `analytics.mart_pipeline_health_summary` | `raw.billing_webhook_events`, `staging.stg_billing_events`, `analytics.fct_subscription_ledger` | 1 audit snapshot row | Tracks raw vs. deduplicated counts, null key counts, unclassified event counts, cumulative net MRR, and freshness lag in hours. |
| `analytics.vw_bi_customer_safe` | `analytics.dim_customer` | 1 row per active `account_id` | Masks raw account label to `Account_<last 4 chars>` and exposes non-sensitive segment, region, and industry attributes for general BI consumers. |

---

## 2. Dependency Chain

```text
raw.* & seeds.event_type_classification
  └── staging.stg_*
        ├── analytics.dim_customer
        ├── analytics.dim_subscription_plan
        │     └── analytics.fct_subscription_ledger
        │           ├── analytics.fct_daily_account_health
        │           ├── analytics.mart_monthly_mrr_bridge
        │           ├── analytics.mart_net_dollar_retention
        │           └── analytics.mart_pipeline_health_summary
        └── analytics.vw_bi_customer_safe (from analytics.dim_customer)