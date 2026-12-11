-- Data Quality Check 2: Referential Integrity & Seed Classification Coverage
-- Expected result: 0 violations across all checks

SELECT
    'fct_ledger_orphan_account_id' AS check_name,
    'SEV-2' AS severity,
    COUNT(*) AS violation_count
FROM analytics.fct_subscription_ledger f
LEFT JOIN analytics.dim_customer c
    ON f.account_id = c.account_id
WHERE c.account_id IS NULL

UNION ALL

SELECT
    'fct_ledger_orphan_plan_id' AS check_name,
    'SEV-2' AS severity,
    COUNT(*) AS violation_count
FROM analytics.fct_subscription_ledger f
LEFT JOIN analytics.dim_subscription_plan p
    ON f.plan_id = p.plan_id
WHERE p.plan_id IS NULL

UNION ALL

SELECT
    'fct_ledger_unclassified_event_type' AS check_name,
    'SEV-1' AS severity,
    COUNT(*) AS violation_count
FROM analytics.fct_subscription_ledger
WHERE bridge_category = 'Unclassified';