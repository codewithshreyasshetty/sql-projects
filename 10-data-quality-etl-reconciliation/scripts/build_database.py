"""Build the SQLite database and export the reporting views as CSV reports.

Usage:
    python3 scripts/build_database.py

Pipeline order: schema, seed (staging), transform (staging -> clean +
quarantine), reporting views. Creates etl.db in the project root
(git-ignored), writes CSVs to reports/ and prints headline KPIs as JSON
to stdout. Standard library only.
"""
import csv
import json
import sqlite3
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DB_PATH = ROOT / "etl.db"
REPORTS = {
    "data_quality_checks.csv":
        "SELECT * FROM vw_data_quality_checks ORDER BY fail_rate_pct DESC",
    "quarantine_summary.csv":
        "SELECT * FROM vw_quarantine_summary ORDER BY quarantined_rows DESC",
    "reconciliation.csv":
        "SELECT * FROM vw_reconciliation ORDER BY run_id",
    "etl_run_trend.csv":
        "SELECT * FROM vw_etl_run_trend ORDER BY run_date",
}


def build(db_path: Path = DB_PATH) -> sqlite3.Connection:
    if db_path.exists():
        db_path.unlink()
    conn = sqlite3.connect(db_path)
    for name in ("01_schema.sql", "02_seed_data.sql", "05_transform.sql",
                 "04_reporting_views.sql"):
        # Wrap each script in one transaction: thousands of seed INSERTs
        # would otherwise autocommit (and fsync) one by one.
        script = (ROOT / "sql" / name).read_text(encoding="utf-8")
        conn.executescript("BEGIN;\n" + script + "\nCOMMIT;")
    conn.commit()
    return conn


def main() -> None:
    conn = build()
    (ROOT / "reports").mkdir(exist_ok=True)
    for filename, query in REPORTS.items():
        cur = conn.execute(query)
        rows = cur.fetchall()
        with open(ROOT / "reports" / filename, "w", newline="",
                  encoding="utf-8") as fh:
            writer = csv.writer(fh)
            writer.writerow([d[0] for d in cur.description])
            writer.writerows(rows)
        print(f"reports/{filename}: {len(rows)} rows")

    staging, clean, quarantined = conn.execute(
        "SELECT (SELECT COUNT(*) FROM staging_orders), "
        "       (SELECT COUNT(*) FROM orders_clean), "
        "       (SELECT COUNT(*) FROM quarantine_orders)").fetchone()
    reasons = dict(conn.execute(
        "SELECT quarantine_reason, quarantined_rows "
        "FROM vw_quarantine_summary").fetchall())
    row_diff, amount_diff = conn.execute(
        "SELECT SUM(row_difference), ROUND(SUM(amount_difference), 2) "
        "FROM vw_reconciliation").fetchone()
    completed_revenue = conn.execute(
        "SELECT ROUND(SUM(amount), 2) FROM orders_clean "
        "WHERE status = 'Completed'").fetchone()[0]
    first_run, last_run = conn.execute(
        "SELECT MIN(quarantine_rate_pct), MAX(quarantine_rate_pct) "
        "FROM vw_etl_run_trend").fetchone()
    run_rates = [r[0] for r in conn.execute(
        "SELECT quarantine_rate_pct FROM vw_etl_run_trend ORDER BY run_date")]
    print(json.dumps({
        "etl_runs": conn.execute(
            "SELECT COUNT(*) FROM etl_runs").fetchone()[0],
        "staging_rows": staging,
        "clean_rows": clean,
        "quarantined_rows": quarantined,
        "quarantine_rate_pct": round(100.0 * quarantined / staging, 2),
        "clean_plus_quarantined_minus_staging": clean + quarantined - staging,
        "reconciliation_row_difference_total": row_diff,
        "reconciliation_amount_difference_total": amount_diff,
        "quarantine_by_reason": reasons,
        "completed_revenue_clean": completed_revenue,
        "quarantine_rate_pct_by_run": run_rates,
        "min_run_quarantine_rate_pct": first_run,
        "max_run_quarantine_rate_pct": last_run,
    }, indent=2))
    conn.close()


if __name__ == "__main__":
    main()
