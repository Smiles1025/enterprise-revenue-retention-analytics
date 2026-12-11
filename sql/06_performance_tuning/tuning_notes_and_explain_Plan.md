# SQL Query Performance Tuning & Execution Plan Notes

## Summary of Optimizations

| Dimension | Before (`before_unoptimized_ndr_query.sql`) | After (`after_optimized_ndr_query.sql`) | Impact |
| :--- | :--- | :--- | :--- |
| **Source Table & Deduplication** | Queries `raw.billing_webhook_events` and re-evaluates `LOWER(TRIM(...))` and `CAST(...)` repeatedly | Reads pre-cleaned `analytics.fct_subscription_ledger` (`month_bucket` as `DATE`, `amount_usd` as `DECIMAL(18,2)`) | Eliminates duplicate webhook retries and repeated type/string parsing |
| **Filter Predicates & Pruning** | Wraps `billing_period_start` in `CAST(... AS DATE)` and `DATE_TRUNC(...)`, preventing partition pruning | Uses direct `DATE` range predicates on `month_bucket` (`>=` and `<`) | Prunes irrelevant date partitions before scanning/aggregating |
| **Join / Subquery Pattern** | Two correlated subqueries per outer row scanning `raw.billing_webhook_events` | Single `GROUP BY` + one `LAG(..., 12)` window pass partitioned by `account_id` | Replaces quadratic/repeated scans with a linear window pass |
| **Safe Division & Nulls** | Potential divide-by-zero or unguarded `NULL` math | Uses `NULLIF(..., 0)` and explicit `COALESCE` checks on eligible `t - 12` cohorts | Prevents runtime division errors and guarantees deterministic NDR output |

---

## Execution Plan Walkthrough (`EXPLAIN`)

### Before (Unoptimized Plan Characteristics)
- **Full Table Scans (`SEQ_SCAN` / Table Scan):** Outer query scans `raw.billing_webhook_events` while each correlated subquery (`e2`, `e3`) triggers repeated scans/filters per account/period.
- **Expression Overhead (`PROJECTION`):** Repeated `CAST`, `LOWER`, `TRIM`, and `DATE_TRUNC` expressions execute across every row before aggregation.
- **High Memory & I/O Amplification:** Re-evaluating event history inside correlated subqueries inflates row processing and temporary spill risk as event volume grows.

### After (Optimized Plan Characteristics)
- **Partition & Predicate Pushdown:** Filter predicates on `month_bucket` push down to the storage/scan layer (`TABLE_SCAN` with `month_bucket` bounds), reading only the required date range.
- **Single Aggregation + Window Pass:** `HASH_GROUP_BY` aggregates `(month_bucket, account_id)` once, followed by a single `WINDOW` operator (`LAG(..., 12)` ordered by `month_bucket` per `account_id`) and a final `HASH_GROUP_BY` by `cohort_month`.

---

## How to Inspect Plans Locally (DuckDB)

```sql
EXPLAIN ANALYZE
-- BEFORE: Unoptimized 12-month Net Dollar Retention (NDR) query
-- Issues:
--   1. Scans full raw webhook table including duplicate retries and unneeded columns (SELECT *).
--   2. Applies functions on indexed/date columns inside WHERE/JOIN clauses, blocking partition pruning.
--   3. Uses correlated subqueries and multiple self-joins across wide event history per account.

SELECT
    DATE_TRUNC('month', CAST(e1.billing_period_start AS DATE)) AS cohort_month,
    COUNT(DISTINCT e1.account_id) AS cohort_accounts,
    SUM(
        (
            SELECT COALESCE(SUM(
                CASE
                    WHEN LOWER(TRIM(e2.event_type)) IN ('new', 'expansion', 'reactivation') THEN CAST(e2.amount_usd AS DECIMAL(18, 2))
                    WHEN LOWER(TRIM(e2.event_type)) IN ('contraction', 'churn') THEN -ABS(CAST(e2.amount_usd AS DECIMAL(18, 2)))
                    ELSE 0
                END
            ), 0)
            FROM raw.billing_webhook_events e2
            WHERE e2.account_id = e1.account_id
              AND DATE_TRUNC('month', CAST(e2.billing_period_start AS DATE))
                  <= DATE_TRUNC('month', CAST(e1.billing_period_start AS DATE)) - INTERVAL '12 months'
        )
    ) AS baseline_mrr_12m_ago,
    SUM(
        (
            SELECT COALESCE(SUM(
                CASE
                    WHEN LOWER(TRIM(e3.event_type)) IN ('new', 'expansion', 'reactivation') THEN CAST(e3.amount_usd AS DECIMAL(18, 2))
                    WHEN LOWER(TRIM(e3.event_type)) IN ('contraction', 'churn') THEN -ABS(CAST(e3.amount_usd AS DECIMAL(18, 2)))
                    ELSE 0
                END
            ), 0)
            FROM raw.billing_webhook_events e3
            WHERE e3.account_id = e1.account_id
              AND DATE_TRUNC('month', CAST(e3.billing_period_start AS DATE))
                  <= DATE_TRUNC('month', CAST(e1.billing_period_start AS DATE))
        )
    ) AS current_mrr_at_month
FROM raw.billing_webhook_events e1
WHERE e1.event_id IS NOT NULL
  AND CAST(e1.billing_period_start AS DATE) >= DATE '2025-01-01'
GROUP BY
    DATE_TRUNC('month', CAST(e1.billing_period_start AS DATE))
ORDER BY
    cohort_month;