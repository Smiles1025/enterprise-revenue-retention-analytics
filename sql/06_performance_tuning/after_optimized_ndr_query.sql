-- AFTER: Optimized 12-month Net Dollar Retention (NDR) query
-- Improvements:
--   1. Reads deduplicated, typed data from `analytics.fct_subscription_ledger` (already partitioned/clustered).
--   2. Filters on direct DATE range predicates (`month_bucket >= ...`) so partition pruning stays active.
--   3. Computes monthly account MRR once and uses a single-pass `LAG(..., 12)` window function instead
--      of correlated subqueries or repeated table scans.

WITH monthly_account_mrr AS (
    SELECT
        month_bucket,
        account_id,
        SUM(amount_usd) AS net_mrr_delta_usd,
        SUM(SUM(amount_usd)) OVER (
            PARTITION BY account_id
            ORDER BY month_bucket
            ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
        ) AS active_mrr_usd
    FROM analytics.fct_subscription_ledger
    WHERE month_bucket >= DATE '2024-01-01'
      AND month_bucket <  DATE '2026-01-01'
    GROUP BY
        month_bucket,
        account_id
),
cohort_comparison AS (
    SELECT
        month_bucket AS cohort_month,
        account_id,
        active_mrr_usd AS current_mrr_usd,
        LAG(active_mrr_usd, 12) OVER (
            PARTITION BY account_id
            ORDER BY month_bucket
        ) AS mrr_12m_ago_usd
    FROM monthly_account_mrr
)
SELECT
    cohort_month,
    COUNT(DISTINCT CASE WHEN COALESCE(mrr_12m_ago_usd, 0) > 0 THEN account_id END) AS tracked_accounts_12m,
    ROUND(SUM(CASE WHEN COALESCE(mrr_12m_ago_usd, 0) > 0 THEN mrr_12m_ago_usd ELSE 0 END), 2) AS baseline_mrr_12m_ago_usd,
    ROUND(SUM(CASE WHEN COALESCE(mrr_12m_ago_usd, 0) > 0 THEN current_mrr_usd ELSE 0 END), 2) AS current_mrr_at_month_usd,
    ROUND(
        100.0 * SUM(CASE WHEN COALESCE(mrr_12m_ago_usd, 0) > 0 THEN current_mrr_usd ELSE 0 END)
        / NULLIF(SUM(CASE WHEN COALESCE(mrr_12m_ago_usd, 0) > 0 THEN mrr_12m_ago_usd ELSE 0 END), 0),
        2
    ) AS net_dollar_retention_pct
FROM cohort_comparison
WHERE cohort_month >= DATE '2025-01-01'
GROUP BY
    cohort_month
ORDER BY
    cohort_month;