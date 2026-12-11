from __future__ import annotations

from datetime import date, datetime
from pathlib import Path

import duckdb
from openpyxl import Workbook
from openpyxl.chart import BarChart, Reference
from openpyxl.styles import Alignment, Font, PatternFill
from openpyxl.utils import get_column_letter

BASE_DIR = Path(__file__).resolve().parent.parent
DB_PATH = BASE_DIR / "warehouse.duckdb"
OUTPUT_PATH = BASE_DIR / "reporting" / "excel" / "Executive_Revenue_Retention_Review.xlsx"

HEADER_FILL = PatternFill(start_color="1F4E78", end_color="1F4E78", fill_type="solid")
SUBHEADER_FILL = PatternFill(start_color="D9E1F2", end_color="D9E1F2", fill_type="solid")
TOTAL_FILL = PatternFill(start_color="F2F2F2", end_color="F2F2F2", fill_type="solid")

HEADER_FONT = Font(name="Calibri", size=11, bold=True, color="FFFFFF")
TITLE_FONT = Font(name="Calibri", size=14, bold=True, color="1F4E78")
SECTION_FONT = Font(name="Calibri", size=11, bold=True, color="1F4E78")
BODY_FONT = Font(name="Calibri", size=10, bold=False, color="000000")
TOTAL_FONT = Font(name="Calibri", size=10, bold=True, color="000000")

CURRENCY_FMT = "$#,##0.00"
INTEGER_FMT = "#,##0"
PERCENT_FMT = "0.00%"
DATE_FMT = "YYYY-MM-DD"


def style_header_row(ws, row_idx: int, col_count: int) -> None:
    for col_idx in range(1, col_count + 1):
        cell = ws.cell(row=row_idx, column=col_idx)
        cell.fill = HEADER_FILL
        cell.font = HEADER_FONT
        cell.alignment = Alignment(horizontal="center", vertical="center", wrap_text=True)
    ws.row_dimensions[row_idx].height = 24


def auto_fit_columns(ws, min_width: int = 12, max_width: int = 34) -> None:
    for col in ws.columns:
        col_letter = get_column_letter(col[0].column)
        max_len = 0
        for cell in col:
            if cell.row in (1, 2):
                continue
            val_str = "" if cell.value is None else str(cell.value)
            if val_str.startswith("="):
                val_str = "123,456.78"
            max_len = max(max_len, len(val_str))
        ws.column_dimensions[col_letter].width = max(min_width, min(max_width, max_len + 4))


def fetch_mart_data(con: duckdb.DuckDBPyConnection) -> tuple[list[dict], list[dict], list[dict]]:
    mrr_rows = con.execute("""
        SELECT
            month_bucket,
            active_ending_accounts,
            active_movement_accounts,
            beginning_mrr_usd,
            new_mrr_usd,
            reactivation_mrr_usd,
            expansion_mrr_usd,
            contraction_mrr_usd,
            churn_mrr_usd,
            ending_mrr_usd,
            ending_arr_usd
        FROM analytics.mart_monthly_mrr_bridge
        ORDER BY month_bucket
    """).fetchall()
    mrr_cols = [
        "month_bucket",
        "active_ending_accounts",
        "active_movement_accounts",
        "beginning_mrr_usd",
        "new_mrr_usd",
        "reactivation_mrr_usd",
        "expansion_mrr_usd",
        "contraction_mrr_usd",
        "churn_mrr_usd",
        "ending_mrr_usd",
        "ending_arr_usd",
    ]
    mrr_data = [dict(zip(mrr_cols, r)) for r in mrr_rows]

    ndr_rows = con.execute("""
        SELECT
            cohort_month,
            segment,
            region,
            eligible_cohort_accounts,
            retained_cohort_accounts,
            starting_mrr_12m_ago_usd,
            current_mrr_from_cohort_usd,
            gross_retained_mrr_usd,
            net_dollar_retention_pct,
            gross_dollar_retention_pct
        FROM analytics.mart_net_dollar_retention
        ORDER BY cohort_month, segment, region
    """).fetchall()
    ndr_cols = [
        "cohort_month",
        "segment",
        "region",
        "eligible_cohort_accounts",
        "retained_cohort_accounts",
        "starting_mrr_12m_ago_usd",
        "current_mrr_from_cohort_usd",
        "gross_retained_mrr_usd",
        "net_dollar_retention_pct",
        "gross_dollar_retention_pct",
    ]
    ndr_data = [dict(zip(ndr_cols, r)) for r in ndr_rows]

    health_rows = con.execute("""
        SELECT
            audit_run_ts_utc,
            raw_row_count,
            raw_distinct_events,
            deduplicated_retry_count,
            raw_null_event_ids,
            stg_row_count,
            ledger_row_count,
            unclassified_event_count,
            cumulative_net_mrr_usd,
            latest_event_utc,
            latest_ingested_utc,
            event_freshness_lag_hours
        FROM analytics.mart_pipeline_health_summary
    """).fetchall()
    health_cols = [
        "audit_run_ts_utc",
        "raw_row_count",
        "raw_distinct_events",
        "deduplicated_retry_count",
        "raw_null_event_ids",
        "stg_row_count",
        "ledger_row_count",
        "unclassified_event_count",
        "cumulative_net_mrr_usd",
        "latest_event_utc",
        "latest_ingested_utc",
        "event_freshness_lag_hours",
    ]
    health_data = [dict(zip(health_cols, r)) for r in health_rows]

    return mrr_data, ndr_data, health_data


def build_executive_summary_sheet(wb: Workbook, mrr_data: list[dict], ndr_data: list[dict]) -> None:
    ws = wb.active
    ws.title = "Executive Summary"
    ws.views.sheetView[0].showGridLines = True

    ws["A1"] = "Executive Revenue & Retention Review"
    ws["A1"].font = TITLE_FONT
    ws["A2"] = f"Generated: {datetime.now().strftime('%Y-%m-%d %H:%M')}"
    ws["A2"].font = Font(name="Calibri", size=10, italic=True, color="595959")

    latest_mrr = mrr_data[-1] if mrr_data else {}
    eligible_ndr = [r for r in ndr_data if (r.get("starting_mrr_12m_ago_usd") or 0) > 0]
    latest_cohort_month = max((r["cohort_month"] for r in eligible_ndr), default=None)
    latest_ndr_slice = [r for r in eligible_ndr if r["cohort_month"] == latest_cohort_month]

    total_start_12m = sum(float(r["starting_mrr_12m_ago_usd"] or 0) for r in latest_ndr_slice)
    total_curr_12m = sum(float(r["current_mrr_from_cohort_usd"] or 0) for r in latest_ndr_slice)
    total_gross_12m = sum(float(r["gross_retained_mrr_usd"] or 0) for r in latest_ndr_slice)
    ndr_ratio = (total_curr_12m / total_start_12m) if total_start_12m > 0 else 0.0
    grr_ratio = (total_gross_12m / total_start_12m) if total_start_12m > 0 else 0.0

    kpis = [
        ("Latest Reporting Month", latest_mrr.get("month_bucket"), DATE_FMT),
        ("Ending MRR (USD)", float(latest_mrr.get("ending_mrr_usd") or 0.0), CURRENCY_FMT),
        ("Ending ARR (USD)", float(latest_mrr.get("ending_arr_usd") or 0.0), CURRENCY_FMT),
        ("Active Ending Accounts", int(latest_mrr.get("active_ending_accounts") or 0), INTEGER_FMT),
        ("Latest 12M Net Dollar Retention (NDR)", ndr_ratio, PERCENT_FMT),
        ("Latest 12M Gross Dollar Retention (GRR)", grr_ratio, PERCENT_FMT),
    ]

    ws["A4"] = "Key Performance Indicators"
    ws["A4"].font = SECTION_FONT
    ws["A5"] = "Metric"
    ws["B5"] = "Value"
    style_header_row(ws, 5, 2)

    for idx, (label, val, num_fmt) in enumerate(kpis, start=6):
        c_label = ws.cell(row=idx, column=1, value=label)
        c_val = ws.cell(row=idx, column=2, value=val)
        c_label.font = BODY_FONT
        c_val.font = TOTAL_FONT
        if num_fmt:
            c_val.number_format = num_fmt
        c_val.alignment = Alignment(horizontal="right" if num_fmt != DATE_FMT else "center")

    auto_fit_columns(ws)


def build_mrr_bridge_sheet(wb: Workbook, mrr_data: list[dict]) -> None:
    ws = wb.create_sheet(title="Monthly MRR Bridge")
    ws.views.sheetView[0].showGridLines = True

    ws["A1"] = "Monthly MRR Waterfall & Bridge"
    ws["A1"].font = TITLE_FONT

    headers = [
        "Month Bucket",
        "Ending Accounts",
        "Movement Accounts",
        "Beginning MRR ($)",
        "New MRR ($)",
        "Reactivation MRR ($)",
        "Expansion MRR ($)",
        "Contraction MRR ($)",
        "Churn MRR ($)",
        "Ending MRR ($)",
        "Ending ARR ($)",
    ]
    header_row = 3
    for col_idx, text in enumerate(headers, start=1):
        ws.cell(row=header_row, column=col_idx, value=text)
    style_header_row(ws, header_row, len(headers))

    start_data_row = header_row + 1
    for i, row in enumerate(mrr_data):
        r_idx = start_data_row + i
        mb = row["month_bucket"]
        if isinstance(mb, datetime):
            mb = mb.date()
        vals = [
            mb,
            int(row["active_ending_accounts"] or 0),
            int(row["active_movement_accounts"] or 0),
            float(row["beginning_mrr_usd"] or 0.0),
            float(row["new_mrr_usd"] or 0.0),
            float(row["reactivation_mrr_usd"] or 0.0),
            float(row["expansion_mrr_usd"] or 0.0),
            float(row["contraction_mrr_usd"] or 0.0),
            float(row["churn_mrr_usd"] or 0.0),
            float(row["ending_mrr_usd"] or 0.0),
            float(row["ending_arr_usd"] or 0.0),
        ]
        for col_idx, val in enumerate(vals, start=1):
            cell = ws.cell(row=r_idx, column=col_idx, value=val)
            cell.font = BODY_FONT
            if col_idx == 1 and isinstance(val, date):
                cell.number_format = DATE_FMT
                cell.alignment = Alignment(horizontal="center")
            elif col_idx in (2, 3):
                cell.number_format = INTEGER_FMT
            elif col_idx >= 4:
                cell.number_format = CURRENCY_FMT

    end_data_row = start_data_row + len(mrr_data) - 1
    if len(mrr_data) > 0:
        tot_row = end_data_row + 1
        ws.cell(row=tot_row, column=1, value="Total / Latest").font = TOTAL_FONT
        ws.cell(row=tot_row, column=2, value=f"=J{end_data_row}").number_format = INTEGER_FMT
        ws.cell(row=tot_row, column=3, value=f"=SUM(C{start_data_row}:C{end_data_row})").number_format = INTEGER_FMT
        for col_idx in range(4, 10):
            col_let = get_column_letter(col_idx)
            cell = ws.cell(row=tot_row, column=col_idx, value=f"=SUM({col_let}{start_data_row}:{col_let}{end_data_row})")
            cell.number_format = CURRENCY_FMT
        ws.cell(row=tot_row, column=10, value=f"=J{end_data_row}").number_format = CURRENCY_FMT
        ws.cell(row=tot_row, column=11, value=f"=K{end_data_row}").number_format = CURRENCY_FMT

        for col_idx in range(1, len(headers) + 1):
            c = ws.cell(row=tot_row, column=col_idx)
            c.font = TOTAL_FONT
            c.fill = TOTAL_FILL

        chart = BarChart()
        chart.type = "col"
        chart.style = 10
        chart.title = "Ending MRR by Month"
        chart.y_axis.title = "MRR (USD)"
        chart.x_axis.title = "Month"
        data_ref = Reference(ws, min_col=10, min_row=header_row, max_row=end_data_row)
        cats_ref = Reference(ws, min_col=1, min_row=start_data_row, max_row=end_data_row)
        chart.add_data(data_ref, titles_from_data=True)
        chart.set_categories(cats_ref)
        chart.legend = None
        chart.width = 16
        chart.height = 9
        ws.add_chart(chart, f"A{tot_row + 2}")

    auto_fit_columns(ws)


def build_cohort_retention_sheet(wb: Workbook, ndr_data: list[dict]) -> None:
    ws = wb.create_sheet(title="Cohort Retention")
    ws.views.sheetView[0].showGridLines = True

    ws["A1"] = "12-Month Cohort Retention (NDR & GRR)"
    ws["A1"].font = TITLE_FONT

    headers = [
        "Cohort Month",
        "Segment",
        "Region",
        "Eligible Accounts",
        "Retained Accounts",
        "Starting MRR 12M Ago ($)",
        "Current Cohort MRR ($)",
        "Gross Retained MRR ($)",
        "Net Dollar Retention",
        "Gross Dollar Retention",
    ]
    header_row = 3
    for col_idx, text in enumerate(headers, start=1):
        ws.cell(row=header_row, column=col_idx, value=text)
    style_header_row(ws, header_row, len(headers))

    start_row = header_row + 1
    for i, row in enumerate(ndr_data):
        r_idx = start_row + i
        cm = row["cohort_month"]
        if isinstance(cm, datetime):
            cm = cm.date()
        ndr_val = float(row["net_dollar_retention_pct"] or 0.0) / 100.0
        grr_val = float(row["gross_dollar_retention_pct"] or 0.0) / 100.0
        vals = [
            cm,
            row["segment"],
            row["region"],
            int(row["eligible_cohort_accounts"] or 0),
            int(row["retained_cohort_accounts"] or 0),
            float(row["starting_mrr_12m_ago_usd"] or 0.0),
            float(row["current_mrr_from_cohort_usd"] or 0.0),
            float(row["gross_retained_mrr_usd"] or 0.0),
            ndr_val,
            grr_val,
        ]
        for col_idx, val in enumerate(vals, start=1):
            cell = ws.cell(row=r_idx, column=col_idx, value=val)
            cell.font = BODY_FONT
            if col_idx == 1 and isinstance(val, date):
                cell.number_format = DATE_FMT
                cell.alignment = Alignment(horizontal="center")
            elif col_idx in (4, 5):
                cell.number_format = INTEGER_FMT
            elif col_idx in (6, 7, 8):
                cell.number_format = CURRENCY_FMT
            elif col_idx in (9, 10):
                cell.number_format = PERCENT_FMT

    auto_fit_columns(ws)


def build_pipeline_health_sheet(wb: Workbook, health_data: list[dict]) -> None:
    ws = wb.create_sheet(title="Pipeline Health")
    ws.views.sheetView[0].showGridLines = True

    ws["A1"] = "Pipeline & Data Quality Audit Summary"
    ws["A1"].font = TITLE_FONT

    ws["A3"] = "Audit Metric"
    ws["B3"] = "Value"
    style_header_row(ws, 3, 2)

    record = health_data[0] if health_data else {}
    rows_to_display = [
        ("Audit Run Timestamp (UTC)", str(record.get("audit_run_ts_utc", "")), None),
        ("Raw Webhook Rows", int(record.get("raw_row_count") or 0), INTEGER_FMT),
        ("Raw Distinct Event IDs", int(record.get("raw_distinct_events") or 0), INTEGER_FMT),
        ("Deduplicated Retry Rows Removed", int(record.get("deduplicated_retry_count") or 0), INTEGER_FMT),
        ("Raw Null Event IDs", int(record.get("raw_null_event_ids") or 0), INTEGER_FMT),
        ("Staging Rows", int(record.get("stg_row_count") or 0), INTEGER_FMT),
        ("Ledger Fact Rows", int(record.get("ledger_row_count") or 0), INTEGER_FMT),
        ("Unclassified Event Rows", int(record.get("unclassified_event_count") or 0), INTEGER_FMT),
        ("Cumulative Net MRR (USD)", float(record.get("cumulative_net_mrr_usd") or 0.0), CURRENCY_FMT),
        ("Latest Event Timestamp (UTC)", str(record.get("latest_event_utc", "")), None),
        ("Latest Ingestion Timestamp (UTC)", str(record.get("latest_ingested_utc", "")), None),
        ("Event Freshness Lag (Hours)", int(record.get("event_freshness_lag_hours") or 0), INTEGER_FMT),
    ]

    for idx, (label, val, num_fmt) in enumerate(rows_to_display, start=4):
        c1 = ws.cell(row=idx, column=1, value=label)
        c2 = ws.cell(row=idx, column=2, value=val)
        c1.font = BODY_FONT
        c2.font = BODY_FONT
        if num_fmt:
            c2.number_format = num_fmt

    auto_fit_columns(ws)


def main() -> None:
    if not DB_PATH.exists():
        raise FileNotFoundError(f"DuckDB database not found at {DB_PATH}. Run scripts/run_pipeline_and_dq.py first.")

    OUTPUT_PATH.parent.mkdir(parents=True, exist_ok=True)
    con = duckdb.connect(str(DB_PATH), read_only=True)
    try:
        mrr_data, ndr_data, health_data = fetch_mart_data(con)
    finally:
        con.close()

    wb = Workbook()
    build_executive_summary_sheet(wb, mrr_data, ndr_data)
    build_mrr_bridge_sheet(wb, mrr_data)
    build_cohort_retention_sheet(wb, ndr_data)
    build_pipeline_health_sheet(wb, health_data)

    wb.save(OUTPUT_PATH)
    print(f"Generated Excel report at {OUTPUT_PATH}")


if __name__ == "__main__":
    main()