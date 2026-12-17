"""Build the SQLite database and export the reporting views as CSV reports.

Usage:
    python3 scripts/build_database.py

Creates saas.db in the project root (git-ignored), writes CSVs to reports/
and prints headline KPIs as JSON to stdout. Standard library only.
"""
import csv
import json
import sqlite3
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DB_PATH = ROOT / "saas.db"
REPORTS = {
    "monthly_mrr.csv": "SELECT * FROM vw_monthly_mrr ORDER BY month",
    "mrr_bridge.csv": "SELECT * FROM vw_mrr_bridge ORDER BY month",
    "account_summary.csv":
        "SELECT * FROM vw_account_summary ORDER BY lifetime_mrr DESC",
    "cohort_retention.csv":
        "SELECT * FROM vw_cohort_retention ORDER BY cohort_month, month_offset",
}

NRR_SQL = """
WITH pairs AS (
    SELECT prior.mrr AS prior_mrr, COALESCE(cur.mrr, 0) AS current_mrr
    FROM subscription_months prior
    LEFT JOIN subscription_months cur
      ON cur.account_id = prior.account_id
     AND cur.month = date(prior.month, '+12 months')
    WHERE prior.month = date((SELECT MAX(month) FROM subscription_months),
                             '-12 months')
)
SELECT ROUND(100.0 * SUM(current_mrr) / SUM(prior_mrr), 1),
       ROUND(100.0 * SUM(MIN(current_mrr, prior_mrr)) / SUM(prior_mrr), 1)
FROM pairs
"""

# Average monthly logo churn over the last 6 churn months.
CHURN_SQL = """
WITH churned AS (
    SELECT date(s.month, '+1 month') AS churn_month, COUNT(*) AS n
    FROM subscription_months s
    WHERE NOT EXISTS (
        SELECT 1 FROM subscription_months x
        WHERE x.account_id = s.account_id
          AND x.month = date(s.month, '+1 month'))
      AND s.month < (SELECT MAX(month) FROM subscription_months)
    GROUP BY churn_month
),
base AS (
    SELECT date(month, '+1 month') AS churn_month, COUNT(*) AS n
    FROM subscription_months
    WHERE month < (SELECT MAX(month) FROM subscription_months)
    GROUP BY churn_month
),
rates AS (
    SELECT b.churn_month,
           100.0 * COALESCE(c.n, 0) / b.n AS churn_pct
    FROM base b LEFT JOIN churned c ON c.churn_month = b.churn_month
)
SELECT ROUND(AVG(churn_pct), 2) FROM (
    SELECT churn_pct FROM rates ORDER BY churn_month DESC LIMIT 6)
"""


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

    first = conn.execute(
        "SELECT month, active_accounts, mrr FROM vw_monthly_mrr "
        "ORDER BY month LIMIT 1").fetchone()
    last = conn.execute(
        "SELECT month, active_accounts, mrr, arpa FROM vw_monthly_mrr "
        "ORDER BY month DESC LIMIT 1").fetchone()
    total_accounts, churned = conn.execute(
        "SELECT COUNT(*), SUM(status = 'Churned') FROM vw_account_summary"
    ).fetchone()
    nrr, grr = conn.execute(NRR_SQL).fetchone()
    avg_churn = conn.execute(CHURN_SQL).fetchone()[0]
    bridge_totals = conn.execute(
        "SELECT ROUND(SUM(new_mrr), 2), ROUND(SUM(expansion_mrr), 2), "
        "ROUND(SUM(contraction_mrr), 2), ROUND(SUM(churned_mrr), 2) "
        "FROM vw_mrr_bridge WHERE month > ?", (first[0],)).fetchone()
    print(json.dumps({
        "total_accounts": total_accounts,
        "active_accounts_latest": last[1],
        "churned_accounts_total": churned,
        "first_month": first[0],
        "last_month": last[0],
        "mrr_first_month": first[2],
        "mrr_latest_month": last[2],
        "arpa_latest_month": last[3],
        "mrr_growth_total_pct": round(100.0 * (last[2] - first[2]) / first[2], 1),
        "nrr_trailing_12m_pct": nrr,
        "grr_trailing_12m_pct": grr,
        "avg_monthly_logo_churn_pct_last_6m": avg_churn,
        "bridge_totals_after_first_month": {
            "new_mrr": bridge_totals[0],
            "expansion_mrr": bridge_totals[1],
            "contraction_mrr": bridge_totals[2],
            "churned_mrr": bridge_totals[3],
        },
    }, indent=2))
    conn.close()


if __name__ == "__main__":
    main()
