CREATE OR REPLACE TABLE analytics.fct_subscription_ledger AS
SELECT
    e.event_id,
    c.customer_sk,
    p.plan_sk,
    e.account_id,
    e.subscription_id,
    e.plan_id,
    e.event_type,
    COALESCE(cls.bridge_category, 'Unclassified') AS bridge_category,
    e.event_ts_utc,
    e.period_start_date,
    e.period_end_date,
    CAST(DATE_TRUNC('month', e.period_start_date) AS DATE) AS month_bucket,
    e.amount_usd
FROM staging.stg_billing_events e
LEFT JOIN analytics.dim_customer c
    ON e.account_id = c.account_id
   AND e.event_ts_utc >= c.effective_from_utc
   AND (e.event_ts_utc < c.effective_to_utc OR c.effective_to_utc IS NULL)
LEFT JOIN analytics.dim_subscription_plan p
    ON e.plan_id = p.plan_id
   AND p.is_current = TRUE
LEFT JOIN seeds.event_type_classification cls
    ON e.event_type = cls.event_type;