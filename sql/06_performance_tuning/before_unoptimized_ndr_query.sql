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