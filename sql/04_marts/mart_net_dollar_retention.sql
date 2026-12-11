CREATE OR REPLACE TABLE analytics.mart_net_dollar_retention AS
WITH month_spine AS (
    SELECT DISTINCT month_bucket
    FROM analytics.fct_subscription_ledger
),
account_spine AS (
    SELECT DISTINCT
        c.account_id,
        c.segment,
        c.region,
        m.month_bucket
    FROM analytics.dim_customer c
    CROSS JOIN month_spine m
    WHERE c.is_current = TRUE
      AND m.month_bucket >= CAST(DATE_TRUNC('month', c.effective_from_utc) AS DATE)
),
monthly_deltas AS (
    SELECT
        account_id,
        month_bucket,
        SUM(amount_usd) AS net_mrr_delta_usd
    FROM analytics.fct_subscription_ledger
    GROUP BY
        account_id,
        month_bucket
),
account_mrr_history AS (
    SELECT
        s.account_id,
        s.segment,
        s.region,
        s.month_bucket,
        SUM(COALESCE(d.net_mrr_delta_usd, 0.00)) OVER (
            PARTITION BY s.account_id
            ORDER BY s.month_bucket
            ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
        ) AS current_mrr_usd
    FROM account_spine s
    LEFT JOIN monthly_deltas d
        ON s.account_id = d.account_id
       AND s.month_bucket = d.month_bucket
),
cohort_lag AS (
    SELECT
        month_bucket AS cohort_month,
        account_id,
        segment,
        region,
        current_mrr_usd,
        LAG(current_mrr_usd, 12) OVER (
            PARTITION BY account_id
            ORDER BY month_bucket
        ) AS starting_mrr_12m_ago_usd
    FROM account_mrr_history
)
SELECT
    cohort_month,
    segment,
    region,
    COUNT(DISTINCT CASE WHEN COALESCE(starting_mrr_12m_ago_usd, 0) > 0 THEN account_id END) AS eligible_cohort_accounts,
    COUNT(DISTINCT CASE WHEN COALESCE(starting_mrr_12m_ago_usd, 0) > 0 AND current_mrr_usd > 0 THEN account_id END) AS retained_cohort_accounts,
    ROUND(SUM(CASE WHEN COALESCE(starting_mrr_12m_ago_usd, 0) > 0 THEN starting_mrr_12m_ago_usd ELSE 0.00 END), 2) AS starting_mrr_12m_ago_usd,
    ROUND(SUM(CASE WHEN COALESCE(starting_mrr_12m_ago_usd, 0) > 0 THEN current_mrr_usd ELSE 0.00 END), 2) AS current_mrr_from_cohort_usd,
    ROUND(
        SUM(
            CASE
                WHEN COALESCE(starting_mrr_12m_ago_usd, 0) > 0
                THEN LEAST(current_mrr_usd, starting_mrr_12m_ago_usd)
                ELSE 0.00
            END
        ),
        2
    ) AS gross_retained_mrr_usd,
    ROUND(
        100.0 * SUM(CASE WHEN COALESCE(starting_mrr_12m_ago_usd, 0) > 0 THEN current_mrr_usd ELSE 0.00 END)
        / NULLIF(SUM(CASE WHEN COALESCE(starting_mrr_12m_ago_usd, 0) > 0 THEN starting_mrr_12m_ago_usd ELSE 0.00 END), 0),
        2
    ) AS net_dollar_retention_pct,
    ROUND(
        100.0 * SUM(
            CASE
                WHEN COALESCE(starting_mrr_12m_ago_usd, 0) > 0
                THEN LEAST(current_mrr_usd, starting_mrr_12m_ago_usd)
                ELSE 0.00
            END
        )
        / NULLIF(SUM(CASE WHEN COALESCE(starting_mrr_12m_ago_usd, 0) > 0 THEN starting_mrr_12m_ago_usd ELSE 0.00 END), 0),
        2
    ) AS gross_dollar_retention_pct
FROM cohort_lag
GROUP BY
    cohort_month,
    segment,
    region
ORDER BY
    cohort_month,
    segment,
    region;