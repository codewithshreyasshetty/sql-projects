"""Build the banking fraud-signals SQLite database and export CSV reports.

Usage:
    python3 scripts/build_database.py

Creates banking.db in the project root (git-ignored), writes CSVs to reports/
and prints headline KPIs as JSON to stdout. Standard library only.
"""
import csv
import json
import sqlite3
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DB_PATH = ROOT / "banking.db"
REPORTS = {'fraud_rule_performance.csv': 'SELECT * FROM vw_fraud_rule_performance', 'channel_fraud.csv': 'SELECT * FROM vw_channel_fraud ORDER BY fraud_rate_pct DESC', 'account_risk.csv': 'SELECT * FROM vw_account_risk ORDER BY fraud_value_inr DESC, flagged_txns DESC', 'flagged_transactions.csv': 'SELECT transaction_id, account_id, txn_ts, amount_inr, channel, merchant_category, city, home_city, amount_ratio, txns_prior_60m, risk_score, is_fraud FROM vw_txn_scored WHERE is_flagged = 1 ORDER BY risk_score DESC, amount_inr DESC'}
KPI_SQL = """
SELECT
    (SELECT COUNT(*) FROM accounts) AS accounts,
    (SELECT COUNT(*) FROM transactions) AS transactions,
    (SELECT SUM(is_fraud) FROM transactions) AS fraud_txns,
    (SELECT ROUND(100.0 * SUM(is_fraud) / COUNT(*), 2) FROM transactions)
        AS fraud_rate_pct,
    (SELECT ROUND(SUM(amount_inr), 2) FROM transactions
      WHERE is_fraud = 1) AS fraud_value_inr,
    (SELECT SUM(is_flagged) FROM vw_txn_scored) AS flagged_txns,
    (SELECT precision_pct FROM vw_fraud_rule_performance) AS rule_precision_pct,
    (SELECT recall_pct FROM vw_fraud_rule_performance) AS rule_recall_pct,
    (SELECT channel FROM vw_channel_fraud
      ORDER BY fraud_rate_pct DESC LIMIT 1) AS highest_fraud_channel,
    (SELECT MAX(fraud_rate_pct) FROM vw_channel_fraud) AS highest_channel_fraud_rate_pct,
    (SELECT COUNT(DISTINCT account_id) FROM transactions
      WHERE is_fraud = 1) AS accounts_with_fraud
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
