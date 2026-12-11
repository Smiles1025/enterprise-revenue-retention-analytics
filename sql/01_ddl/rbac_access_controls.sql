-- Reference Role-Based Access Control (RBAC) & Governed View Layer
-- Note: Local engines like DuckDB do not enforce multi-user GRANTs; these statements
-- represent standard enterprise warehouse governance (Snowflake / BigQuery / Postgres).

-- 1. Create functional warehouse roles
-- CREATE ROLE IF NOT EXISTS role_etl_service;
-- CREATE ROLE IF NOT EXISTS role_finance_analyst;
-- CREATE ROLE IF NOT EXISTS role_bi_reader;

-- 2. Restrict raw & staging PII/webhook tables to ETL service accounts only
-- REVOKE ALL ON SCHEMA raw FROM PUBLIC;
-- REVOKE ALL ON SCHEMA staging FROM PUBLIC;
-- GRANT USAGE ON SCHEMA raw, staging, analytics TO ROLE role_etl_service;
-- GRANT ALL PRIVILEGES ON ALL TABLES IN SCHEMA raw, staging, analytics TO ROLE role_etl_service;

-- 3. Grant Finance/RevOps read access to governed core models & marts
-- GRANT USAGE ON SCHEMA analytics TO ROLE role_finance_analyst;
-- GRANT SELECT ON ALL TABLES IN SCHEMA analytics TO ROLE role_finance_analyst;

-- 4. Expose masked / aggregated views to general BI consumers
CREATE OR REPLACE VIEW analytics.vw_bi_customer_safe AS
SELECT
    customer_sk,
    account_id,
    CONCAT('Account_', RIGHT(account_id, 4)) AS masked_account_label,
    segment,
    region,
    industry,
    is_current
FROM analytics.dim_customer
WHERE is_current = TRUE;