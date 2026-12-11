CREATE OR REPLACE TABLE analytics.dim_subscription_plan AS
SELECT
    MD5(CONCAT(plan_id, '|v1')) AS plan_sk,
    plan_id,
    plan_name,
    tier_rank,
    base_monthly_usd,
    TIMESTAMP '2024-01-01 00:00:00' AS effective_from_utc,
    CAST(NULL AS TIMESTAMP) AS effective_to_utc,
    TRUE AS is_current
FROM staging.stg_subscription_plans;