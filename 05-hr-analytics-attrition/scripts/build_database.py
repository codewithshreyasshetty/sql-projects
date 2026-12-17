"""Build the HR analytics SQLite database and export CSV reports.

Usage:
    python3 scripts/build_database.py

Creates hr.db in the project root (git-ignored), writes CSVs to reports/
and prints headline KPIs as JSON to stdout. Standard library only.
"""
import csv
import json
import sqlite3
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DB_PATH = ROOT / "hr.db"
REPORTS = {'department_attrition.csv': 'SELECT * FROM vw_department_attrition ORDER BY attrition_pct DESC', 'monthly_headcount.csv': 'SELECT * FROM vw_monthly_headcount ORDER BY month', 'manager_span.csv': 'SELECT * FROM vw_manager_span ORDER BY active_reports DESC', 'employee_enriched.csv': 'SELECT employee_id, full_name, department, job_role, location, manager_id, hire_date, exit_date, annual_salary_inr, performance_rating, is_leaver, tenure_years, tenure_band FROM vw_employee_enriched ORDER BY employee_id'}
KPI_SQL = """
SELECT
    (SELECT COUNT(*) FROM employees) AS employees_ever,
    (SELECT COUNT(*) FROM employees WHERE exit_date IS NULL) AS active_employees,
    (SELECT COUNT(*) FROM employees WHERE exit_date IS NOT NULL) AS leavers,
    (SELECT ROUND(100.0 * COUNT(*) / (SELECT COUNT(*) FROM employees), 1)
       FROM employees WHERE exit_date IS NOT NULL) AS overall_attrition_pct,
    (SELECT department FROM vw_department_attrition
      ORDER BY attrition_pct DESC LIMIT 1) AS highest_attrition_department,
    (SELECT MAX(attrition_pct) FROM vw_department_attrition) AS highest_attrition_pct,
    (SELECT department FROM vw_department_attrition
      ORDER BY attrition_pct ASC LIMIT 1) AS lowest_attrition_department,
    (SELECT MIN(attrition_pct) FROM vw_department_attrition) AS lowest_attrition_pct,
    (SELECT ROUND(AVG(tenure_years), 2) FROM vw_employee_enriched
      WHERE is_leaver = 1) AS avg_leaver_tenure_years,
    (SELECT ROUND(AVG(annual_salary_inr)) FROM employees
      WHERE exit_date IS NULL) AS avg_active_salary_inr,
    (SELECT MAX(active_reports) FROM vw_manager_span) AS max_manager_span,
    '2024-12-31' AS snapshot_date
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
