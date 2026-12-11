CREATE OR REPLACE TABLE staging.stg_billing_events AS
WITH ranked_events AS (
    SELECT
        TRIM(event_id) AS event_id,
        TRIM(account_id) AS account_id,
        TRIM(subscription_id) AS subscription_id,
        TRIM(plan_id) AS plan_id,
        LOWER(TRIM(event_type)) AS event_type,
        CAST(event_timestamp AS TIMESTAMP) AS event_ts_utc,
        CAST(billing_period_start AS DATE) AS period_start_date,
        CAST(billing_period_end AS DATE) AS period_end_date,
        COALESCE(CAST(amount_usd AS DECIMAL(18, 2)), 0.00) AS amount_usd,
        CAST(_ingested_at AS TIMESTAMP) AS _ingested_at,
        ROW_NUMBER() OVER (
            PARTITION BY TRIM(event_id)
            ORDER BY
                CAST(_ingested_at AS TIMESTAMP) DESC,
                CAST(event_timestamp AS TIMESTAMP) DESC
        ) AS row_num
    FROM raw.billing_webhook_events
    WHERE event_id IS NOT NULL
      AND TRIM(event_id) <> ''
      AND account_id IS NOT NULL
      AND TRIM(account_id) <> ''
)
SELECT
    event_id,
    account_id,
    subscription_id,
    plan_id,
    event_type,
    event_ts_utc,
    period_start_date,
    period_end_date,
    amount_usd,
    _ingested_at
FROM ranked_events
WHERE row_num = 1;