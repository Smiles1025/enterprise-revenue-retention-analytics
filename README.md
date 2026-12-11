# Enterprise Revenue & Retention Analytics

A reproducible SQL and analytics engineering reference project demonstrating **data modeling, deduplication, data quality enforcement, KPI governance, query performance tuning, and executive reporting** for subscription and cloud revenue operations.

---

## Business Problem & Scope

Multi-product enterprise teams often face conflicting revenue and retention numbers across Finance, Sales, Product, and Customer Success due to:

- **Duplicate or out-of-order source events** (e.g., billing webhook retries, late-arriving timestamps).
- **Inconsistent KPI rules** (e.g., how mid-cycle upgrades, downgrades, refunds, and grace periods affect MRR and churn).
- **Unoptimized warehouse queries** scanning wide event tables without partitioning, clustering, or pre-aggregated marts.
- **Silent data issues** reaching dashboards without automated validation or clear recovery steps.

This repository models an end-to-end warehouse workflow from raw billing/CRM/plan inputs through governed reporting marts and automated data quality checks.

---

## Architecture & Data Flow

```text
  [Raw Sources: Billing Events, CRM Accounts, Plans]
                        │
                        ▼
        02_staging (Deduplication, UTC, Types)
                        │
                        ▼
  03_core_models (SCD Type 2 Dimensions + Ledger Facts)
                        │
          ┌─────────────┴─────────────┐
          ▼                           ▼
  04_marts (KPIs)            05_data_quality (Gate)
          │                           │
          ▼                           ▼
reporting/ (BI & Excel)     Halts / Alerts + Runbook