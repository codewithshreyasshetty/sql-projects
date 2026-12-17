"""Build the SQLite database and export the reporting views as CSV reports.

Usage:
    python3 scripts/build_database.py

Creates inventory.db in the project root (git-ignored), writes CSVs to
reports/ and prints headline KPIs as JSON to stdout.
"""
import csv
import json
import sqlite3
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DB_PATH = ROOT / "inventory.db"
REPORTS = {
    "product_inventory.csv": "SELECT * FROM vw_product_inventory ORDER BY sales_revenue DESC",
    "warehouse_utilisation.csv": "SELECT * FROM vw_warehouse_utilisation ORDER BY utilisation_pct DESC",
    "reorder_alerts.csv": "SELECT * FROM vw_reorder_alerts ORDER BY days_of_cover ASC",
    "supplier_performance.csv": "SELECT * FROM vw_supplier_performance ORDER BY on_time_pct ASC",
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
            (SELECT COUNT(*) FROM products),
            (SELECT COUNT(*) FROM warehouses),
            (SELECT COUNT(*) FROM suppliers),
            (SELECT COUNT(*) FROM stock_movements),
            (SELECT SUM(quantity_on_hand) FROM inventory),
            (SELECT ROUND(SUM(stock_value_at_cost), 2) FROM vw_product_inventory),
            (SELECT SUM(units_sold) FROM vw_product_inventory),
            (SELECT ROUND(SUM(sales_revenue), 2) FROM vw_product_inventory),
            (SELECT COUNT(*) FROM vw_reorder_alerts),
            (SELECT COUNT(*) FROM vw_product_inventory
             WHERE avg_daily_demand > 0 AND days_of_cover < 14),
            (SELECT COUNT(*) FROM vw_product_inventory WHERE units_sold <= 5),
            (SELECT ROUND(SUM(stock_value_at_cost), 2) FROM vw_product_inventory
             WHERE units_sold <= 5),
            (SELECT ROUND(AVG(utilisation_pct), 1) FROM vw_warehouse_utilisation),
            (SELECT ROUND(100.0 * SUM(CASE WHEN received_date IS NOT NULL
                                           AND received_date <= expected_date
                                          THEN 1 ELSE 0 END)
                          / SUM(CASE WHEN received_date IS NOT NULL THEN 1 ELSE 0 END), 1)
             FROM purchase_orders)
        """
    ).fetchone()
    print(json.dumps({
        "products": row[0],
        "warehouses": row[1],
        "suppliers": row[2],
        "stock_movements": row[3],
        "units_on_hand": row[4],
        "stock_value_at_cost": row[5],
        "units_sold_jan_jun_2026": row[6],
        "sales_revenue_jan_jun_2026": row[7],
        "reorder_alert_lines": row[8],
        "products_under_14d_cover": row[9],
        "dead_or_slow_products_sold_le_5": row[10],
        "dead_or_slow_stock_value": row[11],
        "avg_warehouse_utilisation_pct": row[12],
        "supplier_on_time_pct": row[13],
    }, indent=2))
    conn.close()


if __name__ == "__main__":
    main()
