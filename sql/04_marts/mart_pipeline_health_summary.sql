CREATE OR REPLACE TABLE analytics.mart_pipeline_health_summary AS
WITH raw_stats AS (
    SELECT
        COUNT(*) AS raw_row_count,
        COUNT(DISTINCT event_id) AS raw_distinct_events,
        COUNT(CASE WHEN event_id IS NULL OR TRIM(event_id) = '' THEN 1 END) AS raw_null_event_ids,
        MAX(CAST(_ingested_at AS TIMESTAMP)) AS latest_ingested_utc
    FROM raw.billing_webhook_events
),
stg_stats AS (
    SELECT
        COUNT(*) AS stg_row_count,
        MAX(event_ts_utc) AS latest_event_utc
    FROM staging.stg_billing_events
),
ledger_stats AS (
    SELECT
        COUNT(*) AS ledger_row_count,
        COUNT(CASE WHEN bridge_category = 'Unclassified' THEN 1 END) AS unclassified_event_count,
        ROUND(SUM(amount_usd), 2) AS cumulative_net_mrr_usd
    FROM analytics.fct_subscription_ledger
)
SELECT
    CURRENT_TIMESTAMP AS audit_run_ts_utc,
    r.raw_row_count,
    r.raw_distinct_events,
    (r.raw_row_count - r.raw_distinct_events) AS deduplicated_retry_count,
    r.raw_null_event_ids,
    s.stg_row_count,
    l.ledger_row_count,
    l.unclassified_event_count,
    l.cumulative_net_mrr_usd,
    s.latest_event_utc,
    r.latest_ingested_utc,
    DATE_DIFF('hour', s.latest_event_utc, CURRENT_TIMESTAMP) AS event_freshness_lag_hours
FROM raw_stats r
CROSS JOIN stg_stats s
CROSS JOIN ledger_stats l;