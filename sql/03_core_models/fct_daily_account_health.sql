CREATE OR REPLACE TABLE analytics.fct_daily_account_health AS
WITH date_bounds AS (
    SELECT
        MIN(period_start_date) AS min_date,
        MAX(period_start_date) AS max_date
    FROM analytics.fct_subscription_ledger
),
calendar_days AS (
    SELECT
        CAST(gs.generate_series AS DATE) AS metric_date
    FROM date_bounds b,
         GENERATE_SERIES(b.min_date, b.max_date, INTERVAL '1 day') AS gs
),
daily_deltas AS (
    SELECT
        account_id,
        period_start_date AS metric_date,
        LAST_VALUE(plan_id) OVER (
            PARTITION BY account_id, period_start_date
            ORDER BY event_ts_utc
            ROWS BETWEEN UNBOUNDED PRECEDING AND UNBOUNDED FOLLOWING
        ) AS latest_plan_id,
        SUM(amount_usd) OVER (
            PARTITION BY account_id, period_start_date
        ) AS daily_mrr_delta,
        COUNT(*) OVER (
            PARTITION BY account_id, period_start_date
        ) AS daily_event_count,
        ROW_NUMBER() OVER (
            PARTITION BY account_id, period_start_date
            ORDER BY event_ts_utc DESC
        ) AS rn
    FROM analytics.fct_subscription_ledger
),
account_day_spine AS (
    SELECT
        c.account_id,
        d.metric_date,
        COALESCE(dd.daily_mrr_delta, 0.00) AS daily_mrr_delta,
        COALESCE(dd.daily_event_count, 0) AS daily_event_count,
        dd.latest_plan_id
    FROM analytics.dim_customer c
    CROSS JOIN calendar_days d
    LEFT JOIN daily_deltas dd
        ON c.account_id = dd.account_id
       AND d.metric_date = dd.metric_date
       AND dd.rn = 1
    WHERE c.is_current = TRUE
      AND d.metric_date >= CAST(c.effective_from_utc AS DATE)
),
running_health AS (
    SELECT
        account_id,
        metric_date,
        LAST_VALUE(latest_plan_id IGNORE NULLS) OVER (
            PARTITION BY account_id
            ORDER BY metric_date
            ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
        ) AS active_plan_id,
        SUM(daily_mrr_delta) OVER (
            PARTITION BY account_id
            ORDER BY metric_date
            ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
        ) AS active_mrr_usd,
        SUM(daily_event_count) OVER (
            PARTITION BY account_id
            ORDER BY metric_date
            ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
        ) AS cumulative_events
    FROM account_day_spine
)
SELECT
    account_id,
    metric_date,
    COALESCE(active_plan_id, 'UNASSIGNED') AS active_plan_id,
    ROUND(active_mrr_usd, 2) AS active_mrr_usd,
    cumulative_events,
    CASE
        WHEN active_mrr_usd > 0 THEN 'Active'
        WHEN cumulative_events > 0 AND active_mrr_usd <= 0 THEN 'Churned'
        ELSE 'Prospect'
    END AS account_status
FROM running_health
WHERE cumulative_events > 0;