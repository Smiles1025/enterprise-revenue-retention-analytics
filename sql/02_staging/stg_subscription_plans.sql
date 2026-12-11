CREATE OR REPLACE TABLE staging.stg_subscription_plans AS
SELECT DISTINCT
    TRIM(plan_id) AS plan_id,
    TRIM(plan_name) AS plan_name,
    CAST(tier_rank AS INTEGER) AS tier_rank,
    CAST(base_monthly_usd AS DECIMAL(18, 2)) AS base_monthly_usd
FROM raw.subscription_plans
WHERE plan_id IS NOT NULL
  AND TRIM(plan_id) <> '';