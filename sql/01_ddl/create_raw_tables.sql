CREATE SCHEMA IF NOT EXISTS raw;
CREATE SCHEMA IF NOT EXISTS seeds;

CREATE TABLE IF NOT EXISTS raw.billing_webhook_events (
    event_id              VARCHAR,
    account_id            VARCHAR,
    subscription_id       VARCHAR,
    plan_id               VARCHAR,
    event_type            VARCHAR,
    event_timestamp       VARCHAR,
    billing_period_start  VARCHAR,
    billing_period_end    VARCHAR,
    amount_usd            VARCHAR,
    _ingested_at          VARCHAR
);

CREATE TABLE IF NOT EXISTS raw.crm_accounts (
    account_id            VARCHAR,
    account_name          VARCHAR,
    segment               VARCHAR,
    region                VARCHAR,
    industry              VARCHAR,
    created_at            VARCHAR
);

CREATE TABLE IF NOT EXISTS raw.subscription_plans (
    plan_id               VARCHAR,
    plan_name             VARCHAR,
    tier_rank             INTEGER,
    base_monthly_usd      DECIMAL(18, 2)
);

CREATE TABLE IF NOT EXISTS seeds.event_type_classification (
    event_type            VARCHAR PRIMARY KEY,
    bridge_category       VARCHAR NOT NULL,
    mrr_sign              INTEGER NOT NULL
);