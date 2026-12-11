CREATE OR REPLACE TABLE analytics.mart_monthly_mrr_bridge AS
WITH month_spine AS (
    SELECT DISTINCT month_bucket
    FROM analytics.fct_subscription_ledger
),
account_spine AS (
    SELECT DISTINCT
        a.account_id,
        m.month_bucket
    FROM analytics.dim_customer a
    CROSS JOIN month_spine m
    WHERE a.is_current = TRUE
      AND m.month_bucket >= CAST(DATE_TRUNC('month', a.effective_from_utc) AS DATE)
),
monthly_movements AS (
    SELECT
        account_id,
        month_bucket,
        SUM(CASE WHEN event_type = 'new' THEN amount_usd ELSE 0.00 END) AS new_mrr_usd,
        SUM(CASE WHEN event_type = 'expansion' THEN amount_usd ELSE 0.00 END) AS expansion_mrr_usd,
        SUM(CASE WHEN event_type = 'reactivation' THEN amount_usd ELSE 0.00 END) AS reactivation_mrr_usd,
        SUM(CASE WHEN event_type = 'contraction' THEN ABS(amount_usd) ELSE 0.00 END) AS contraction_mrr_usd,
        SUM(CASE WHEN event_type = 'churn' THEN ABS(amount_usd) ELSE 0.00 END) AS churn_mrr_usd,
        SUM(amount_usd) AS net_movement_usd,
        COUNT(*) AS movement_event_count
    FROM analytics.fct_subscription_ledger
    GROUP BY
        account_id,
        month_bucket
),
account_monthly_state AS (
    SELECT
        s.account_id,
        s.month_bucket,
        COALESCE(mm.new_mrr_usd, 0.00) AS new_mrr_usd,
        COALESCE(mm.expansion_mrr_usd, 0.00) AS expansion_mrr_usd,
        COALESCE(mm.reactivation_mrr_usd, 0.00) AS reactivation_mrr_usd,
        COALESCE(mm.contraction_mrr_usd, 0.00) AS contraction_mrr_usd,
        COALESCE(mm.churn_mrr_usd, 0.00) AS churn_mrr_usd,
        COALESCE(mm.movement_event_count, 0) AS movement_event_count,
        COALESCE(
            SUM(COALESCE(mm.net_movement_usd, 0.00)) OVER (
                PARTITION BY s.account_id
                ORDER BY s.month_bucket
                ROWS BETWEEN UNBOUNDED PRECEDING AND 1 PRECEDING
            ),
            0.00
        ) AS beginning_mrr_usd,
        SUM(COALESCE(mm.net_movement_usd, 0.00)) OVER (
            PARTITION BY s.account_id
            ORDER BY s.month_bucket
            ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
        ) AS ending_mrr_usd
    FROM account_spine s
    LEFT JOIN monthly_movements mm
        ON s.account_id = mm.account_id
       AND s.month_bucket = mm.month_bucket
)
SELECT
    month_bucket,
    COUNT(DISTINCT CASE WHEN ending_mrr_usd > 0 THEN account_id END) AS active_ending_accounts,
    COUNT(DISTINCT CASE WHEN movement_event_count > 0 THEN account_id END) AS active_movement_accounts,
    ROUND(SUM(beginning_mrr_usd), 2) AS beginning_mrr_usd,
    ROUND(SUM(new_mrr_usd), 2) AS new_mrr_usd,
    ROUND(SUM(reactivation_mrr_usd), 2) AS reactivation_mrr_usd,
    ROUND(SUM(expansion_mrr_usd), 2) AS expansion_mrr_usd,
    ROUND(SUM(contraction_mrr_usd), 2) AS contraction_mrr_usd,
    ROUND(SUM(churn_mrr_usd), 2) AS churn_mrr_usd,
    ROUND(SUM(ending_mrr_usd), 2) AS ending_mrr_usd,
    ROUND(SUM(ending_mrr_usd) * 12.0, 2) AS ending_arr_usd
FROM account_monthly_state
GROUP BY
    month_bucket
ORDER BY
    month_bucket;