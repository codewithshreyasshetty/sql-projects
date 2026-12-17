"""Build the SQLite database and export the reporting views as CSV reports.

Usage:
    python3 scripts/build_database.py

Creates logistics.db in the project root (git-ignored), writes CSVs to
reports/ and prints headline KPIs as JSON to stdout. Standard library only.
"""
import csv
import json
import sqlite3
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DB_PATH = ROOT / "logistics.db"
REPORTS = {
    "carrier_scorecard.csv":
        "SELECT * FROM vw_carrier_scorecard ORDER BY on_time_pct DESC",
    "lane_performance.csv":
        "SELECT * FROM vw_lane_performance ORDER BY on_time_pct ASC",
    "monthly_delivery_trend.csv":
        "SELECT * FROM vw_monthly_delivery_trend ORDER BY ship_month",
    "shipment_performance.csv":
        "SELECT * FROM vw_shipment_performance ORDER BY shipment_id",
}


def build(db_path: Path = DB_PATH) -> sqlite3.Connection:
    if db_path.exists():
        db_path.unlink()
    conn = sqlite3.connect(db_path)
    for name in ("01_schema.sql", "02_seed_data.sql", "04_reporting_views.sql"):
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

    row = conn.execute("""
        SELECT COUNT(*),
               SUM(status = 'Delivered'),
               SUM(status = 'In Transit'),
               SUM(status = 'Lost'),
               ROUND(100.0 * AVG(on_time), 1),
               ROUND(AVG(transit_days), 2),
               ROUND(SUM(shipping_cost), 2),
               ROUND(SUM(shipping_cost) / SUM(weight_kg), 2),
               ROUND(100.0 * SUM(damaged) / SUM(status = 'Delivered'), 2),
               ROUND(100.0 * AVG(exception_flag), 2),
               MIN(ship_date), MAX(ship_date)
        FROM vw_shipment_performance
    """).fetchone()
    best = conn.execute(
        "SELECT carrier_name, on_time_pct, cost_per_kg "
        "FROM vw_carrier_scorecard ORDER BY on_time_pct DESC LIMIT 1"
    ).fetchone()
    worst = conn.execute(
        "SELECT carrier_name, on_time_pct, cost_per_kg "
        "FROM vw_carrier_scorecard ORDER BY on_time_pct ASC LIMIT 1"
    ).fetchone()
    worst_lane = conn.execute(
        "SELECT lane, on_time_pct FROM vw_lane_performance "
        "ORDER BY on_time_pct ASC LIMIT 1").fetchone()
    peak = conn.execute(
        "SELECT ROUND(AVG(on_time_pct), 1) FROM vw_monthly_delivery_trend "
        "WHERE substr(ship_month, 6, 2) IN ('11', '12')").fetchone()[0]
    off_peak = conn.execute(
        "SELECT ROUND(AVG(on_time_pct), 1) FROM vw_monthly_delivery_trend "
        "WHERE substr(ship_month, 6, 2) NOT IN ('11', '12')").fetchone()[0]
    print(json.dumps({
        "shipments": row[0],
        "delivered": row[1],
        "in_transit": row[2],
        "lost": row[3],
        "on_time_pct": row[4],
        "avg_transit_days": row[5],
        "total_shipping_cost": row[6],
        "cost_per_kg": row[7],
        "damage_rate_pct": row[8],
        "exception_rate_pct": row[9],
        "ship_date_range": [row[10], row[11]],
        "best_carrier": {"name": best[0], "on_time_pct": best[1],
                         "cost_per_kg": best[2]},
        "worst_carrier": {"name": worst[0], "on_time_pct": worst[1],
                          "cost_per_kg": worst[2]},
        "worst_lane": {"lane": worst_lane[0], "on_time_pct": worst_lane[1]},
        "avg_on_time_pct_peak_months_nov_dec": peak,
        "avg_on_time_pct_other_months": off_peak,
    }, indent=2))
    conn.close()


if __name__ == "__main__":
    main()
