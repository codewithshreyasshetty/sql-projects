"""Build the healthcare operations SQLite database and export CSV reports.

Usage:
    python3 scripts/build_database.py

Creates healthcare.db in the project root (git-ignored), writes CSVs to reports/
and prints headline KPIs as JSON to stdout. Standard library only.
"""
import csv
import json
import sqlite3
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DB_PATH = ROOT / "healthcare.db"
REPORTS = {'department_ops.csv': 'SELECT * FROM vw_department_ops ORDER BY no_show_rate_pct DESC', 'doctor_workload.csv': 'SELECT * FROM vw_doctor_workload ORDER BY completed DESC', 'monthly_ops.csv': 'SELECT * FROM vw_monthly_ops ORDER BY appointment_month', 'lead_time_no_show.csv': 'SELECT lead_time_band, COUNT(*) AS appointments, SUM(is_no_show) AS no_shows, ROUND(100.0 * SUM(is_no_show) / NULLIF(SUM(is_completed) + SUM(is_no_show), 0), 1) AS no_show_rate_pct FROM vw_appointment_enriched GROUP BY lead_time_band ORDER BY MIN(lead_days)'}
KPI_SQL = """
SELECT
    (SELECT COUNT(*) FROM appointments) AS appointments,
    (SELECT COUNT(*) FROM patients) AS patients,
    (SELECT COUNT(*) FROM doctors) AS doctors,
    (SELECT SUM(is_completed) FROM vw_appointment_enriched) AS completed,
    (SELECT SUM(is_no_show) FROM vw_appointment_enriched) AS no_shows,
    (SELECT ROUND(100.0 * SUM(is_no_show)
        / (SUM(is_completed) + SUM(is_no_show)), 1)
       FROM vw_appointment_enriched) AS overall_no_show_rate_pct,
    (SELECT department FROM vw_department_ops
      ORDER BY no_show_rate_pct DESC LIMIT 1) AS highest_no_show_department,
    (SELECT MAX(no_show_rate_pct) FROM vw_department_ops) AS highest_no_show_rate_pct,
    (SELECT ROUND(AVG(wait_minutes), 1) FROM appointments) AS avg_wait_minutes,
    (SELECT department FROM vw_department_ops
      ORDER BY avg_wait_minutes DESC LIMIT 1) AS longest_wait_department,
    (SELECT MAX(avg_wait_minutes) FROM vw_department_ops) AS longest_avg_wait_minutes
"""


def build(db_path: Path = DB_PATH) -> sqlite3.Connection:
    """Build a fresh database from the SQL files and return the connection."""
    if db_path.exists():
        db_path.unlink()
    conn = sqlite3.connect(db_path)
    conn.execute("PRAGMA foreign_keys = ON")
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
    cur = conn.execute(KPI_SQL)
    kpis = dict(zip([d[0] for d in cur.description], cur.fetchone()))
    print(json.dumps(kpis, indent=2))
    conn.close()


if __name__ == "__main__":
    main()
