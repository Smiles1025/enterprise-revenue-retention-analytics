CREATE OR REPLACE TABLE analytics.dim_customer AS
WITH versioned_accounts AS (
    SELECT
        account_id,
        account_name,
        segment,
        region,
        industry,
        created_at_utc AS effective_from_utc,
        LEAD(created_at_utc) OVER (
            PARTITION BY account_id
            ORDER BY created_at_utc
        ) AS effective_to_utc
    FROM staging.stg_crm_accounts
)
SELECT
    MD5(CONCAT(account_id, '|', CAST(effective_from_utc AS VARCHAR))) AS customer_sk,
    account_id,
    account_name,
    segment,
    region,
    industry,
    effective_from_utc,
    effective_to_utc,
    CASE WHEN effective_to_utc IS NULL THEN TRUE ELSE FALSE END AS is_current
FROM versioned_accounts;