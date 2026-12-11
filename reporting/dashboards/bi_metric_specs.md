```markdown
# BI Dashboard & Metric Specifications

This document defines the visual layout, source tables, filters, drill-downs, and display standards for the **Enterprise Revenue & Retention Executive Dashboard**.

---

## 1. Source Binding & Refresh Rules

- **Primary Marts:** `analytics.mart_monthly_mrr_bridge`, `analytics.mart_net_dollar_retention`, `analytics.mart_pipeline_health_summary`.
- **Refresh Cadence:** Scheduled daily after `scripts/run_pipeline_and_dq.py` completes with `0` data quality violations.
- **Stale Data Banner:** Display `latest_event_utc` and `event_freshness_lag_hours` from `analytics.mart_pipeline_health_summary`; highlight in warning state when `event_freshness_lag_hours > 24`.

---

## 2. Global Dashboard Filters

| Filter Control | Source Field | Default Selection | Behavior |
| :--- | :--- | :--- | :--- |
| **Reporting Period** | `month_bucket` / `cohort_month` | Last 12–15 months | Applies consistently across trend charts and KPI cards |
| **Customer Segment** | `segment` (`All`, `Enterprise`, `Mid-Market`, `SMB`) | `All` | Filters cohort retention tables and segment breakdowns |
| **Region** | `region` (`All`, `North America`, `EMEA`, `APAC`) | `All` | Filters regional retention and account comparisons |

---

## 3. Page & Visual Specifications

### Page 1: Executive Revenue & MRR Bridge
1. **Top KPI Cards (Current Month):**
   - **Ending MRR (`$`) & Ending ARR (`$`)** from `analytics.mart_monthly_mrr_bridge.ending_mrr_usd` and `ending_arr_usd`.
   - **Net MRR Change (`$`)** (`ending_mrr_usd - beginning_mrr_usd`) with month-over-month delta badge.
   - **12-Month NDR (`%`)** from `analytics.mart_net_dollar_retention.net_dollar_retention_pct`.
2. **Monthly MRR Waterfall / Bridge Chart:**
   - **X-Axis:** Bridge components (`Beginning MRR`, `+ New MRR`, `+ Reactivation MRR`, `+ Expansion MRR`, `- Contraction MRR`, `- Churn MRR`, `Ending MRR`) for selected `month_bucket`.
   - **Tooltip:** Exact USD amount, share of beginning MRR, and `active_movement_accounts`.
3. **MRR & ARR Trend Line:**
   - **X-Axis:** `month_bucket` (ascending).
   - **Y-Axis:** USD (`$0` baseline; formatted as `$#,##0`).

### Page 2: Cohort Retention (NDR & GRR)
1. **Cohort Retention Table / Heatmap:**
   - **Rows:** `cohort_month`.
   - **Columns:** `eligible_cohort_accounts`, `retained_cohort_accounts`, `starting_mrr_12m_ago_usd`, `current_mrr_from_cohort_usd`, `gross_dollar_retention_pct`, `net_dollar_retention_pct`.
   - **Formatting:** Percentages formatted to 2 decimal places (`0.00%`); currency formatted to whole dollars (`$#,##0`).
2. **NDR vs. GRR Comparison Chart:**
   - Compares `net_dollar_retention_pct` against `gross_dollar_retention_pct` across `cohort_month` to distinguish expansion-driven growth from core churn/contraction stability.

### Page 3: Pipeline & Data Quality Health
1. **Ingestion & Deduplication Summary:**
   - Displays `raw_row_count`, `deduplicated_retry_count`, `raw_null_event_ids`, `stg_row_count`, and `ledger_row_count` from `analytics.mart_pipeline_health_summary`.
2. **Governance & Audit Status:**
   - Confirms `unclassified_event_count = 0` and surfaces `audit_run_ts_utc` so business users can verify data currency before leadership reviews.