CREATE OR REPLACE TABLE staging.stg_crm_accounts AS
WITH ranked_accounts AS (
    SELECT
        TRIM(account_id) AS account_id,
        TRIM(account_name) AS account_name,
        COALESCE(NULLIF(TRIM(segment), ''), 'Unassigned') AS segment,
        COALESCE(NULLIF(TRIM(region), ''), 'Unassigned') AS region,
        NULLIF(TRIM(industry), '') AS industry,
        CAST(created_at AS TIMESTAMP) AS created_at_utc,
        ROW_NUMBER() OVER (
            PARTITION BY TRIM(account_id)
            ORDER BY CAST(created_at AS TIMESTAMP) DESC
        ) AS row_num
    FROM raw.crm_accounts
    WHERE account_id IS NOT NULL
      AND TRIM(account_id) <> ''
)
SELECT
    account_id,
    account_name,
    segment,
    region,
    industry,
    created_at_utc
FROM ranked_accounts
WHERE row_num = 1;