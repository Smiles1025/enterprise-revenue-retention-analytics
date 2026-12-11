CREATE SCHEMA IF NOT EXISTS staging;
CREATE SCHEMA IF NOT EXISTS analytics;

CREATE TABLE IF NOT EXISTS staging.stg_billing_events (
    event_id              VARCHAR PRIMARY KEY,
    account_id            VARCHAR NOT NULL,
    subscription_id       VARCHAR NOT NULL,
    plan_id               VARCHAR NOT NULL,
    event_type            VARCHAR NOT NULL,
    event_ts_utc          TIMESTAMP NOT NULL,
    period_start_date     DATE NOT NULL,
    period_end_date       DATE NOT NULL,
    amount_usd            DECIMAL(18, 2) NOT NULL,
    _ingested_at          TIMESTAMP NOT NULL
);

CREATE TABLE IF NOT EXISTS analytics.dim_customer (
    customer_sk           VARCHAR PRIMARY KEY,
    account_id            VARCHAR NOT NULL,
    account_name          VARCHAR NOT NULL,
    segment               VARCHAR NOT NULL,
    region                VARCHAR NOT NULL,
    industry              VARCHAR,
    effective_from_utc    TIMESTAMP NOT NULL,
    effective_to_utc      TIMESTAMP,
    is_current            BOOLEAN NOT NULL
);

CREATE TABLE IF NOT EXISTS analytics.dim_subscription_plan (
    plan_sk               VARCHAR PRIMARY KEY,
    plan_id               VARCHAR NOT NULL,
    plan_name             VARCHAR NOT NULL,
    tier_rank             INTEGER NOT NULL,
    base_monthly_usd      DECIMAL(18, 2) NOT NULL,
    effective_from_utc    TIMESTAMP NOT NULL,
    effective_to_utc      TIMESTAMP,
    is_current            BOOLEAN NOT NULL
);

CREATE TABLE IF NOT EXISTS analytics.fct_subscription_ledger (
    event_id              VARCHAR PRIMARY KEY,
    customer_sk           VARCHAR NOT NULL,
    plan_sk               VARCHAR NOT NULL,
    account_id            VARCHAR NOT NULL,
    subscription_id       VARCHAR NOT NULL,
    plan_id               VARCHAR NOT NULL,
    event_type            VARCHAR NOT NULL,
    bridge_category       VARCHAR NOT NULL,
    event_ts_utc          TIMESTAMP NOT NULL,
    period_start_date     DATE NOT NULL,
    period_end_date       DATE NOT NULL,
    month_bucket          DATE NOT NULL,
    amount_usd            DECIMAL(18, 2) NOT NULL
);

CREATE TABLE IF NOT EXISTS analytics.fct_daily_account_health (
    account_id            VARCHAR NOT NULL,
    metric_date           DATE NOT NULL,
    active_plan_id        VARCHAR NOT NULL,
    active_mrr_usd        DECIMAL(18, 2) NOT NULL,
    cumulative_events     INTEGER NOT NULL,
    account_status        VARCHAR NOT NULL,
    PRIMARY KEY (account_id, metric_date)
);