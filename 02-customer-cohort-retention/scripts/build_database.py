"""Build the SQLite database and export the reporting views as CSV reports.

Usage:
    python3 scripts/build_database.py

Creates cohort.db in the project root (git-ignored), writes CSVs to reports/
and prints headline KPIs as JSON to stdout.
"""
import csv
import json
import sqlite3
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DB_PATH = ROOT / "cohort.db"
REPORTS = {
    "cohort_retention.csv": "SELECT * FROM vw_cohort_retention ORDER BY cohort_month, period_index",
    "channel_retention.csv": "SELECT * FROM vw_channel_retention ORDER BY acquisition_channel, period_index",
    "customer_ltv.csv": "SELECT * FROM vw_customer_ltv ORDER BY lifetime_revenue DESC",
    "monthly_new_returning.csv": "SELECT * FROM vw_monthly_new_returning ORDER BY order_month",
}


def build(db_path: Path = DB_PATH) -> sqlite3.Connection:
    if db_path.exists():
        db_path.unlink()
    conn = sqlite3.connect(db_path)
    for name in ("01_schema.sql", "02_seed_data.sql", "04_reporting_views.sql"):
        conn.executescript((ROOT / "sql" / name).read_text(encoding="utf-8"))
    conn.commit()
    return conn


def main() -> None:
    conn = build()
    (ROOT / "reports").mkdir(exist_ok=True)
    for filename, query in REPORTS.items():
        cur = conn.execute(query)
        rows = cur.fetchall()
        with open(ROOT / "reports" / filename, "w", newline="", encoding="utf-8") as fh:
            writer = csv.writer(fh)
            writer.writerow([d[0] for d in cur.description])
            writer.writerows(rows)
        print(f"reports/{filename}: {len(rows)} rows")

    row = conn.execute(
        """
        SELECT
            (SELECT COUNT(*) FROM customers),
            (SELECT COUNT(DISTINCT cohort_month) FROM vw_customer_ltv),
            (SELECT COUNT(*) FROM vw_completed_orders),
            (SELECT ROUND(SUM(order_amount), 2) FROM vw_completed_orders),
            (SELECT ROUND(100.0 * SUM(CASE WHEN completed_orders >= 2 THEN 1 ELSE 0 END)
                          / SUM(CASE WHEN completed_orders >= 1 THEN 1 ELSE 0 END), 1)
             FROM vw_customer_ltv),
            (SELECT ROUND(AVG(lifetime_revenue), 2) FROM vw_customer_ltv),
            (SELECT retention_pct FROM vw_channel_retention
             WHERE period_index = 6 ORDER BY retention_pct DESC LIMIT 1),
            (SELECT acquisition_channel FROM vw_channel_retention
             WHERE period_index = 6 ORDER BY retention_pct DESC LIMIT 1),
            (SELECT MIN(order_month) FROM vw_monthly_new_returning),
            (SELECT MAX(order_month) FROM vw_monthly_new_returning)
        """
    ).fetchone()
    print(json.dumps({
        "customers": row[0],
        "cohorts": row[1],
        "completed_orders": row[2],
        "total_revenue": row[3],
        "repeat_purchase_rate_pct": row[4],
        "ltv_per_signup": row[5],
        "best_channel_month6_retention_pct": row[6],
        "best_channel_month6": row[7],
        "first_order_month": row[8],
        "last_order_month": row[9],
    }, indent=2))
    conn.close()


if __name__ == "__main__":
    main()
