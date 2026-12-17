"""Build the SQLite database and export the reporting views as CSV reports.

Usage:
    python3 scripts/build_database.py

Creates sales.db in the project root (git-ignored) and writes CSVs to reports/.
"""
import csv
import json
import sqlite3
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DB_PATH = ROOT / "sales.db"
REPORTS = {
    "monthly_sales.csv": "SELECT * FROM vw_monthly_sales ORDER BY order_month",
    "category_performance.csv": "SELECT * FROM vw_category_performance ORDER BY revenue DESC",
    "product_performance.csv": "SELECT * FROM vw_product_performance ORDER BY revenue DESC",
    "customer_summary.csv": "SELECT * FROM vw_customer_summary ORDER BY lifetime_revenue DESC",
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

    kpis = conn.execute(
        """
        SELECT
            (SELECT COUNT(*) FROM customers),
            (SELECT COUNT(*) FROM orders WHERE status = 'Completed'),
            (SELECT ROUND(SUM(revenue), 2) FROM vw_monthly_sales),
            (SELECT ROUND(SUM(profit), 2) FROM vw_monthly_sales),
            (SELECT MIN(order_month) FROM vw_monthly_sales),
            (SELECT MAX(order_month) FROM vw_monthly_sales)
        """
    ).fetchone()
    print(json.dumps({
        "customers": kpis[0],
        "completed_orders": kpis[1],
        "total_revenue": kpis[2],
        "total_profit": kpis[3],
        "first_month": kpis[4],
        "last_month": kpis[5],
    }, indent=2))
    conn.close()


if __name__ == "__main__":
    main()
