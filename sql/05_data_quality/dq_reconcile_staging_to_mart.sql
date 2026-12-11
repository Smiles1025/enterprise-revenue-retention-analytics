-- Data Quality Check 4: End-to-End Dollar Reconciliation (Staging -> Ledger -> Monthly MRR Bridge)
-- Expected result: 0 violations within $0.01 rounding tolerance

WITH stg_monthly AS (
    SELECT
        CAST(DATE_TRUNC('month', period_start_date) AS DATE) AS month_bucket,
        ROUND(SUM(amount_usd), 2) AS stg_net_usd
    FROM staging.stg_billing_events
    GROUP BY 1
),
ledger_monthly AS (
    SELECT
        month_bucket,
        ROUND(SUM(amount_usd), 2) AS ledger_net_usd
    FROM analytics.fct_subscription_ledger
    GROUP BY 1
),
mart_monthly AS (
    SELECT
        month_bucket,
        ROUND(ending_mrr_usd - beginning_mrr_usd, 2) AS mart_net_usd,
        ROUND(
            (beginning_mrr_usd + new_mrr_usd + reactivation_mrr_usd + expansion_mrr_usd
             - contraction_mrr_usd - churn_mrr_usd) - ending_mrr_usd,
            2
        ) AS bridge_identity_diff_usd
    FROM analytics.mart_monthly_mrr_bridge
)
SELECT
    'stg_to_ledger_monthly_mrr_mismatch' AS check_name,
    'SEV-1' AS severity,
    COUNT(*) AS violation_count
FROM stg_monthly s
FULL OUTER JOIN ledger_monthly l
    ON s.month_bucket = l.month_bucket
WHERE ABS(COALESCE(s.stg_net_usd, 0.00) - COALESCE(l.ledger_net_usd, 0.00)) > 0.01

UNION ALL

SELECT
    'ledger_to_mart_monthly_mrr_mismatch' AS check_name,
    'SEV-1' AS severity,
    COUNT(*) AS violation_count
FROM ledger_monthly l
FULL OUTER JOIN mart_monthly m
    ON l.month_bucket = m.month_bucket
WHERE ABS(COALESCE(l.ledger_net_usd, 0.00) - COALESCE(m.mart_net_usd, 0.00)) > 0.01

UNION ALL

SELECT
    'mart_bridge_accounting_identity_mismatch' AS check_name,
    'SEV-1' AS severity,
    COUNT(*) AS violation_count
FROM mart_monthly
WHERE ABS(bridge_identity_diff_usd) > 0.01;