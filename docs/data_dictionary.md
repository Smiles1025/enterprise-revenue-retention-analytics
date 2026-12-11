# Data Dictionary

This document defines the table grain, primary/foreign keys, data types, sensitivity classifications, and column-level descriptions across all staging, core model, and mart layers.

---

## Classification Legend

- **Sensitivity Tags:**
  - `Internal - Confidential`: Restricted to authorized Finance, RevOps, Executive, and Analytics roles.
  - `Internal - General`: Standard operational or reference metadata with no financial/customer PII.
- **Key Tags:** `PK` = Primary Key, `FK` = Foreign Key, `NK` = Natural Key.

---

## 1. Staging Layer (`staging.*`)

### `staging.stg_billing_events`
- **Grain:** One deduplicated billing event per `event_id` (retaining the latest `_ingested_at` record).
- **Sensitivity:** `Internal - Confidential`
- **Source:** `raw.billing_webhook_events`

| Column Name | Data Type | Key / Nullability | Description |
| :--- | :--- | :--- | :--- |
| `event_id` | `VARCHAR` | `PK`, `NOT NULL` | Unique identifier assigned by the upstream billing webhook system. |
| `account_id` | `VARCHAR` | `FK`, `NOT NULL` | Customer account identifier linking to `analytics.dim_customer`. |
| `subscription_id` | `VARCHAR` | `NOT NULL` | Subscription contract identifier associated with the billing event. |
| `plan_id` | `VARCHAR` | `FK`, `NOT NULL` | Subscription plan identifier linking to `analytics.dim_subscription_plan`. |
| `event_type` | `VARCHAR` | `NOT NULL` | Normalized lowercase event classification (`new`, `expansion`, `contraction`, `churn`, `reactivation`). |
| `event_ts_utc` | `TIMESTAMP` | `NOT NULL` | Event occurrence timestamp normalized to UTC. |
| `period_start_date` | `DATE` | `NOT NULL` | First calendar date of the covered billing period. |
| `period_end_date` | `DATE` | `NOT NULL` | Last calendar date of the covered billing period. |
| `amount_usd` | `DECIMAL(18,2)` | `NOT NULL` | Signed monthly recurring revenue delta in USD (positive for gains, negative for reductions/churn). |
| `_ingested_at` | `TIMESTAMP` | `NOT NULL` | UTC timestamp when the webhook payload landed in the raw layer. |

---

## 2. Core Dimensions & Facts (`analytics.*`)

### `analytics.dim_customer`
- **Grain:** One row per customer account (`account_id`).
- **Sensitivity:** `Internal - Confidential`
- **Source:** `raw.crm_accounts`

| Column Name | Data Type | Key / Nullability | Description |
| :--- | :--- | :--- | :--- |
| `account_id` | `VARCHAR` | `PK`, `NOT NULL` | Unique CRM account identifier. |
| `account_name` | `VARCHAR` | `NOT NULL` | Official commercial name of the customer organization. |
| `segment` | `VARCHAR` | `NOT NULL` | Commercial market tier (`SMB`, `Mid-Market`, `Enterprise`). |
| `region` | `VARCHAR` | `NOT NULL` | Assigned sales/operations territory (`North America`, `EMEA`, `APAC`). |
| `industry` | `VARCHAR` | `NULLABLE` | Primary vertical classification of the customer account. |
| `created_at_utc` | `TIMESTAMP` | `NOT NULL` | Account creation timestamp in CRM normalized to UTC. |

### `analytics.dim_subscription_plan`
- **Grain:** One row per commercial subscription plan (`plan_id`).
- **Sensitivity:** `Internal - General`
- **Source:** `raw.subscription_plans`

| Column Name | Data Type | Key / Nullability | Description |
| :--- | :--- | :--- | :--- |
| `plan_id` | `VARCHAR` | `PK`, `NOT NULL` | Unique identifier for the subscription product tier. |
| `plan_name` | `VARCHAR` | `NOT NULL` | Display name of the subscription plan. |
| `tier_rank` | `INTEGER` | `NOT NULL` | Ordinal product hierarchy (`1` = Starter, `2` = Growth, `3` = Enterprise) used to validate upgrades vs. downgrades. |
| `base_monthly_usd` | `DECIMAL(18,2)` | `NOT NULL` | Standard list monthly recurring price in USD. |

### `analytics.fct_subscription_ledger`
- **Grain:** One immutable recurring revenue movement event per `event_id`.
- **Sensitivity:** `Internal - Confidential`
- **Source:** `staging.stg_billing_events`, `seeds.event_type_classification`

| Column Name | Data Type | Key / Nullability | Description |
| :--- | :--- | :--- | :--- |
| `event_id` | `VARCHAR` | `PK`, `NOT NULL` | Unique billing movement identifier. |
| `account_id` | `VARCHAR` | `FK`, `NOT NULL` | Foreign key to `analytics.dim_customer.account_id`. |
| `subscription_id` | `VARCHAR` | `NOT NULL` | Associated subscription contract identifier. |
| `plan_id` | `VARCHAR` | `FK`, `NOT NULL` | Foreign key to `analytics.dim_subscription_plan.plan_id`. |
| `event_type` | `VARCHAR` | `NOT NULL` | Normalized movement code (`new`, `expansion`, `contraction`, `churn`, `reactivation`). |
| `bridge_category` | `VARCHAR` | `NOT NULL` | Executive reporting label (`New MRR`, `Expansion MRR`, `Contraction MRR`, `Churn MRR`, `Reactivation MRR`). |
| `event_ts_utc` | `TIMESTAMP` | `NOT NULL` | UTC timestamp when the billing event occurred. |
| `period_start_date` | `DATE` | `NOT NULL` | Start date of the billing period impacted by the movement. |
| `period_end_date` | `DATE` | `NOT NULL` | End date of the billing period impacted by the movement. |
| `month_bucket` | `DATE` | `NOT NULL` | First day of the reporting month (`DATE_TRUNC('month', period_start_date)`). |
| `amount_usd` | `DECIMAL(18,2)` | `NOT NULL` | Signed MRR impact in USD. |

---

## 3. Reporting Marts (`analytics.mart_*`)

### `analytics.mart_monthly_mrr_bridge`
- **Grain:** One summary row per calendar reporting month (`month_bucket`).
- **Sensitivity:** `Internal - Confidential`
- **Source:** `analytics.fct_subscription_ledger`

| Column Name | Data Type | Key / Nullability | Description |
| :--- | :--- | :--- | :--- |
| `month_bucket` | `DATE` | `PK`, `NOT NULL` | First day of the reporting month. |
| `active_movement_accounts` | `BIGINT` | `NOT NULL` | Count of distinct accounts with recorded MRR movement in the month. |
| `beginning_mrr_usd` | `DECIMAL(18,2)` | `NOT NULL` | Total active MRR carried into the start of `month_bucket`. |
| `new_mrr_usd` | `DECIMAL(18,2)` | `NOT NULL` | Total MRR added from first-time customer subscriptions. |
| `reactivation_mrr_usd` | `DECIMAL(18,2)` | `NOT NULL` | Total MRR restored from previously churned accounts. |
| `expansion_mrr_usd` | `DECIMAL(18,2)` | `NOT NULL` | Total MRR gained from upgrades or seat additions on active accounts. |
| `contraction_mrr_usd` | `DECIMAL(18,2)` | `NOT NULL` | Positive magnitude of MRR lost from downgrades or seat reductions. |
| `churn_mrr_usd` | `DECIMAL(18,2)` | `NOT NULL` | Positive magnitude of MRR lost from full account cancellations. |
| `ending_mrr_usd` | `DECIMAL(18,2)` | `NOT NULL` | Total active MRR at the close of `month_bucket` (`Beginning + New + Reactivation + Expansion - Contraction - Churn`). |