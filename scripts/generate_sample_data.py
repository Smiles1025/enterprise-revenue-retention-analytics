from __future__ import annotations

import csv
import random
from datetime import datetime, timedelta, timezone
from pathlib import Path

BASE_DIR = Path(__file__).resolve().parent.parent
RAW_DIR = BASE_DIR / "data" / "raw"
SEEDS_DIR = BASE_DIR / "data" / "seeds"


def ensure_dirs() -> None:
    RAW_DIR.mkdir(parents=True, exist_ok=True)
    SEEDS_DIR.mkdir(parents=True, exist_ok=True)


def write_csv(path: Path, fieldnames: list[str], rows: list[dict]) -> None:
    with path.open("w", newline="", encoding="utf-8") as f:
        writer = csv.DictWriter(f, fieldnames=fieldnames)
        writer.writeheader()
        writer.writerows(rows)


def generate_seed_event_classifications() -> None:
    rows = [
        {"event_type": "new", "bridge_category": "New MRR", "mrr_sign": 1},
        {"event_type": "expansion", "bridge_category": "Expansion MRR", "mrr_sign": 1},
        {"event_type": "reactivation", "bridge_category": "Reactivation MRR", "mrr_sign": 1},
        {"event_type": "contraction", "bridge_category": "Contraction MRR", "mrr_sign": -1},
        {"event_type": "churn", "bridge_category": "Churn MRR", "mrr_sign": -1},
    ]
    write_csv(
        SEEDS_DIR / "seed_event_type_classification.csv",
        ["event_type", "bridge_category", "mrr_sign"],
        rows,
    )


def generate_plans() -> list[dict]:
    plans = [
        {"plan_id": "PLAN_STARTER", "plan_name": "Starter Cloud", "tier_rank": 1, "base_monthly_usd": 500.00},
        {"plan_id": "PLAN_GROWTH", "plan_name": "Growth Platform", "tier_rank": 2, "base_monthly_usd": 1500.00},
        {"plan_id": "PLAN_ENTERPRISE", "plan_name": "Enterprise Suite", "tier_rank": 3, "base_monthly_usd": 4000.00},
    ]
    write_csv(
        RAW_DIR / "raw_subscription_plans.csv",
        ["plan_id", "plan_name", "tier_rank", "base_monthly_usd"],
        plans,
    )
    return plans


def generate_accounts(count: int = 25) -> list[dict]:
    segments = ["Mid-Market", "Enterprise", "SMB"]
    regions = ["North America", "EMEA", "APAC"]
    industries = ["FinTech", "Healthcare", "Manufacturing", "Retail", "SaaS"]
    rows = []
    for i in range(1, count + 1):
        acct_id = f"ACCT_{i:04d}"
        rows.append(
            {
                "account_id": acct_id,
                "account_name": f"Enterprise Account {i:02d}",
                "segment": segments[i % len(segments)],
                "region": regions[i % len(regions)],
                "industry": industries[i % len(industries)],
                "created_at": "2024-01-10T00:00:00Z",
            }
        )
    write_csv(
        RAW_DIR / "raw_crm_accounts.csv",
        ["account_id", "account_name", "segment", "region", "industry", "created_at"],
        rows,
    )
    return rows


def generate_billing_events(accounts: list[dict], plans: list[dict], seed: int = 42) -> None:
    rng = random.Random(seed)
    now_utc = datetime.now(timezone.utc).replace(microsecond=0)
    rows: list[dict] = []
    event_counter = 1

    # Generate 15 months of monthly billing cycles up to current month
    start_month = (now_utc.replace(day=1) - timedelta(days=420)).replace(day=1)

    for acct in accounts:
        acct_id = acct["account_id"]
        current_plan = rng.choice(plans[:2])
        current_mrr = current_plan["base_monthly_usd"]
        is_active = True
        started_in_cohort = False

        for month_idx in range(15):
            year = start_month.year + (start_month.month - 1 + month_idx) // 12
            month = (start_month.month - 1 + month_idx) % 12 + 1
            period_start = datetime(year, month, 1, tzinfo=timezone.utc)
            next_month = (period_start + timedelta(days=32)).replace(day=1)
            period_end = next_month - timedelta(seconds=1)
            event_ts = period_start + timedelta(hours=rng.randint(1, 12))

            if not started_in_cohort:
                event_type = "new"
                amount_usd = current_mrr
                started_in_cohort = True
                is_active = True
            elif not is_active:
                if rng.random() < 0.20:
                    event_type = "reactivation"
                    current_plan = rng.choice(plans[:2])
                    current_mrr = current_plan["base_monthly_usd"]
                    amount_usd = current_mrr
                    is_active = True
                else:
                    continue
            else:
                roll = rng.random()
                if roll < 0.12 and current_plan["tier_rank"] < 3:
                    event_type = "expansion"
                    next_plan = next(p for p in plans if p["tier_rank"] == current_plan["tier_rank"] + 1)
                    delta = round(next_plan["base_monthly_usd"] - current_mrr, 2)
                    current_plan = next_plan
                    current_mrr = next_plan["base_monthly_usd"]
                    amount_usd = delta
                elif roll < 0.20 and current_plan["tier_rank"] > 1:
                    event_type = "contraction"
                    prev_plan = next(p for p in plans if p["tier_rank"] == current_plan["tier_rank"] - 1)
                    delta = round(prev_plan["base_monthly_usd"] - current_mrr, 2)
                    current_plan = prev_plan
                    current_mrr = prev_plan["base_monthly_usd"]
                    amount_usd = delta
                elif roll < 0.26:
                    event_type = "churn"
                    amount_usd = round(-current_mrr, 2)
                    current_mrr = 0.00
                    is_active = False
                else:
                    # Steady recurring period (no net MRR change event needed, or flat renewal marker)
                    continue

            event_id = f"EVT_{event_counter:06d}"
            event_counter += 1
            ingested_at = event_ts + timedelta(minutes=rng.randint(2, 45))

            base_row = {
                "event_id": event_id,
                "account_id": acct_id,
                "subscription_id": f"SUB_{acct_id}",
                "plan_id": current_plan["plan_id"],
                "event_type": event_type,
                "event_timestamp": event_ts.isoformat(),
                "billing_period_start": period_start.date().isoformat(),
                "billing_period_end": period_end.date().isoformat(),
                "amount_usd": f"{amount_usd:.2f}",
                "_ingested_at": ingested_at.isoformat(),
            }
            rows.append(base_row)

            # Inject realistic duplicate webhook retry (~8% of events) with later ingestion timestamp
            if rng.random() < 0.08:
                dup_row = dict(base_row)
                dup_row["_ingested_at"] = (ingested_at + timedelta(minutes=15)).isoformat()
                rows.append(dup_row)

    write_csv(
        RAW_DIR / "raw_billing_webhook_events.csv",
        [
            "event_id",
            "account_id",
            "subscription_id",
            "plan_id",
            "event_type",
            "event_timestamp",
            "billing_period_start",
            "billing_period_end",
            "amount_usd",
            "_ingested_at",
        ],
        rows,
    )


def main() -> None:
    ensure_dirs()
    generate_seed_event_classifications()
    plans = generate_plans()
    accounts = generate_accounts()
    generate_billing_events(accounts, plans)
    print(f"Generated synthetic raw & seed files in {RAW_DIR} and {SEEDS_DIR}")


if __name__ == "__main__":
    main()