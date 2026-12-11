-- Data Quality Check 1: Uniqueness and Not-Null Enforcement
-- Expected result: 0 violations across all checks

SELECT
    'stg_billing_events_duplicate_event_id' AS check_name,
    'SEV-1' AS severity,
    COUNT(*) - COUNT(DISTINCT event_id) AS violation_count
FROM staging.stg_billing_events

UNION ALL

SELECT
    'stg_billing_events_null_required_keys' AS check_name,
    'SEV-1' AS severity,
    COUNT(*) AS violation_count
FROM staging.stg_billing_events
WHERE event_id IS NULL
   OR account_id IS NULL
   OR subscription_id IS NULL
   OR plan_id IS NULL
   OR event_ts_utc IS NULL
   OR amount_usd IS NULL

UNION ALL

SELECT
    'dim_customer_duplicate_current_account' AS check_name,
    'SEV-1' AS severity,
    COUNT(*) - COUNT(DISTINCT account_id) AS violation_count
FROM analytics.dim_customer
WHERE is_current = TRUE;