"""Build the SQLite database and export the reporting views as CSV reports.

Usage:
    python3 scripts/build_database.py

Creates marketing.db in the project root (git-ignored), writes CSVs to
reports/ and prints headline KPIs as JSON to stdout.
"""
import csv
import json
import sqlite3
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DB_PATH = ROOT / "marketing.db"
REPORTS = {
    "campaign_performance.csv": "SELECT * FROM vw_campaign_performance ORDER BY roas DESC",
    "funnel_by_channel.csv": "SELECT * FROM vw_funnel_by_channel ORDER BY lead_to_customer_pct DESC",
    "lead_funnel.csv": "SELECT * FROM vw_lead_funnel ORDER BY lead_date, lead_id",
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
            (SELECT COUNT(*) FROM campaigns),
            (SELECT COUNT(*) FROM leads),
            (SELECT SUM(is_customer) FROM vw_lead_funnel),
            (SELECT ROUND(SUM(spend), 2) FROM campaigns),
            (SELECT ROUND(SUM(revenue), 2) FROM vw_lead_funnel),
            (SELECT ROUND(100.0 * SUM(is_customer) / COUNT(*), 2) FROM vw_lead_funnel),
            (SELECT channel FROM vw_funnel_by_channel
             ORDER BY lead_to_customer_pct DESC LIMIT 1),
            (SELECT lead_to_customer_pct FROM vw_funnel_by_channel
             ORDER BY lead_to_customer_pct DESC LIMIT 1),
            (SELECT ROUND(AVG(days_to_convert), 1) FROM vw_lead_funnel WHERE is_customer = 1)
        """
    ).fetchone()
    spend, revenue, customers = row[3], row[4], row[2]
    print(json.dumps({
        "campaigns": row[0],
        "leads": row[1],
        "customers": customers,
        "total_spend": spend,
        "attributed_revenue": revenue,
        "blended_cac": round(spend / customers, 2),
        "blended_roas": round(revenue / spend, 2),
        "lead_to_customer_pct": row[5],
        "best_converting_channel": row[6],
        "best_channel_lead_to_customer_pct": row[7],
        "avg_days_to_convert": row[8],
    }, indent=2))
    conn.close()


if __name__ == "__main__":
    main()
