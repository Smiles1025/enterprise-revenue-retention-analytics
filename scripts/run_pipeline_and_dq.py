from __future__ import annotations

import sys
from pathlib import Path

import duckdb

BASE_DIR = Path(__file__).resolve().parent.parent
DB_PATH = BASE_DIR / "warehouse.duckdb"
RAW_DIR = BASE_DIR / "data" / "raw"
SEEDS_DIR = BASE_DIR / "data" / "seeds"
SQL_DIR = BASE_DIR / "sql"

BUILD_FOLDERS = [
    "01_ddl",
    "02_staging",
    "03_core_models",
    "04_marts",
]

DQ_FOLDER = "05_data_quality"


def run_sql_file(con: duckdb.DuckDBPyConnection, sql_path: Path) -> None:
    sql_text = sql_path.read_text(encoding="utf-8").strip()
    if not sql_text:
        return
    print(f"  -> Executing {sql_path.relative_to(BASE_DIR)}")
    con.execute(sql_text)


def execute_ddl_layer(con: duckdb.DuckDBPyConnection) -> None:
    ddl_dir = SQL_DIR / "01_ddl"
    print("\n=== Step 1: Running DDL Scripts ===")
    for sql_file in sorted(ddl_dir.glob("*.sql")):
        run_sql_file(con, sql_file)


def load_raw_and_seeds(con: duckdb.DuckDBPyConnection) -> None:
    print("\n=== Step 2: Loading Raw & Seed CSVs ===")
    csv_mappings = [
        ("raw.billing_webhook_events", RAW_DIR / "raw_billing_webhook_events.csv"),
        ("raw.crm_accounts", RAW_DIR / "raw_crm_accounts.csv"),
        ("raw.subscription_plans", RAW_DIR / "raw_subscription_plans.csv"),
        ("seeds.event_type_classification", SEEDS_DIR / "seed_event_type_classification.csv"),
    ]
    for target_table, csv_path in csv_mappings:
        if not csv_path.exists():
            raise FileNotFoundError(
                f"Missing required input file: {csv_path}. Run scripts/generate_sample_data.py first."
            )
        print(f"  -> Loading {csv_path.relative_to(BASE_DIR)} into {target_table}")
        con.execute(f"""
            CREATE OR REPLACE TABLE {target_table} AS
            SELECT * FROM read_csv_auto('{csv_path.as_posix()}', header=True, all_varchar=False);
        """)


def execute_transformation_layers(con: duckdb.DuckDBPyConnection) -> None:
    for folder in BUILD_FOLDERS:
        if folder == "01_ddl":
            continue
        layer_dir = SQL_DIR / folder
        if not layer_dir.exists():
            raise FileNotFoundError(f"Expected SQL directory not found: {layer_dir}")

        print(f"\n=== Running Layer: {folder} ===")
        for sql_file in sorted(layer_dir.glob("*.sql")):
            run_sql_file(con, sql_file)


def run_data_quality_gates(con: duckdb.DuckDBPyConnection) -> tuple[int, int]:
    dq_dir = SQL_DIR / DQ_FOLDER
    if not dq_dir.exists():
        raise FileNotFoundError(f"Data quality directory not found: {dq_dir}")

    blocking_failures = 0
    warnings = 0

    print("\n=== Data Quality Gate Results ===")
    for sql_file in sorted(dq_dir.glob("*.sql")):
        sql_text = sql_file.read_text(encoding="utf-8").strip()
        if not sql_text:
            continue

        rows = con.execute(sql_text).fetchall()
        for check_name, severity, violation_count in rows:
            if violation_count == 0:
                status = "PASS"
            elif severity in ("SEV-1", "SEV-2"):
                status = "FAIL"
                blocking_failures += 1
            else:
                status = "WARN"
                warnings += 1

            print(
                f"[{status}] ({severity}) {sql_file.name} :: {check_name} -> violations={violation_count}"
            )

    return blocking_failures, warnings


def main() -> None:
    con = duckdb.connect(str(DB_PATH))
    try:
        execute_ddl_layer(con)
        load_raw_and_seeds(con)
        execute_transformation_layers(con)
        blocking_failures, warnings = run_data_quality_gates(con)

        if blocking_failures > 0:
            print(
                f"\nPipeline HALTED: {blocking_failures} blocking violation(s) and {warnings} warning(s)."
            )
            sys.exit(1)

        print(
            f"\nPipeline SUCCEEDED: 0 blocking violations ({warnings} non-blocking warning(s))."
        )
    finally:
        con.close()


if __name__ == "__main__":
    main()