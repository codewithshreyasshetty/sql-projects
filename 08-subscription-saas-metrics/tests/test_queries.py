"""Sanity and reconciliation tests for the SaaS metrics project.

Run with either:
    python3 -m unittest discover -s tests -v
    python3 tests/test_queries.py
Standard library only. Builds a throwaway database in a temp directory.
"""
import importlib.util
import sqlite3
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
spec = importlib.util.spec_from_file_location(
    "build_database", ROOT / "scripts" / "build_database.py")
build_database = importlib.util.module_from_spec(spec)
spec.loader.exec_module(build_database)


def analysis_queries():
    text = (ROOT / "sql" / "03_analysis_queries.sql").read_text(encoding="utf-8")
    # Strip comment lines, then split on statement terminators.
    lines = [ln for ln in text.splitlines() if not ln.strip().startswith("--")]
    return [q.strip() for q in "\n".join(lines).split(";") if q.strip()]


class TestSaasMetrics(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tmp = tempfile.TemporaryDirectory()
        cls.conn = build_database.build(Path(cls.tmp.name) / "test.db")

    @classmethod
    def tearDownClass(cls):
        cls.conn.close()
        cls.tmp.cleanup()

    def scalar(self, sql):
        return self.conn.execute(sql).fetchone()[0]

    def test_views_exist(self):
        views = {r[0] for r in self.conn.execute(
            "SELECT name FROM sqlite_master WHERE type = 'view'")}
        self.assertTrue({"vw_monthly_mrr", "vw_mrr_bridge",
                         "vw_account_summary", "vw_cohort_retention"} <= views)

    def test_all_analysis_queries_execute_and_return_rows(self):
        queries = analysis_queries()
        self.assertGreaterEqual(len(queries), 8)
        for i, query in enumerate(queries, start=1):
            rows = self.conn.execute(query).fetchall()
            self.assertGreater(len(rows), 0, f"Q{i} returned no rows")

    def test_panel_has_no_gaps_before_churn(self):
        # Active months per account must equal the span first..last month,
        # i.e. churn is a clean exit with no missing months in between.
        bad = self.scalar("""
            SELECT COUNT(*) FROM vw_account_summary
            WHERE active_months !=
                (CAST(strftime('%Y', last_active_month) AS INTEGER)
                 - CAST(strftime('%Y', first_month) AS INTEGER)) * 12
                + CAST(strftime('%m', last_active_month) AS INTEGER)
                - CAST(strftime('%m', first_month) AS INTEGER) + 1
        """)
        self.assertEqual(bad, 0)

    def test_bridge_reconciles_to_mrr_change(self):
        # For every month after the first, bridge net change = MRR change.
        mismatches = self.scalar("""
            SELECT COUNT(*) FROM vw_mrr_bridge b
            JOIN vw_monthly_mrr m ON m.month = b.month
            WHERE m.mrr_change IS NOT NULL
              AND ABS(b.net_mrr_change - m.mrr_change) > 0.01
        """)
        self.assertEqual(mismatches, 0)

    def test_bridge_components_have_expected_signs(self):
        bad = self.scalar("""
            SELECT COUNT(*) FROM vw_mrr_bridge
            WHERE new_mrr < 0 OR expansion_mrr < 0
               OR contraction_mrr > 0 OR churned_mrr > 0
        """)
        self.assertEqual(bad, 0)

    def test_active_plus_churned_equals_total_accounts(self):
        total, active, churned = self.conn.execute("""
            SELECT COUNT(*), SUM(status = 'Active'), SUM(status = 'Churned')
            FROM vw_account_summary""").fetchone()
        self.assertEqual(active + churned, total)
        latest = self.scalar(
            "SELECT active_accounts FROM vw_monthly_mrr "
            "ORDER BY month DESC LIMIT 1")
        self.assertEqual(active, latest)

    def test_cohort_retention_is_monotonic_and_bounded(self):
        bad = self.scalar("""
            SELECT COUNT(*) FROM vw_cohort_retention
            WHERE retention_pct < 0 OR retention_pct > 100
               OR retained_accounts > cohort_size
        """)
        self.assertEqual(bad, 0)
        # Retention never rises as offset grows within a cohort.
        rises = self.scalar("""
            SELECT COUNT(*) FROM vw_cohort_retention a
            JOIN vw_cohort_retention b
              ON b.cohort_month = a.cohort_month
             AND b.month_offset = a.month_offset + 1
            WHERE b.retained_accounts > a.retained_accounts
        """)
        self.assertEqual(rises, 0)

    def test_mrr_and_arpa_positive_every_month(self):
        bad = self.scalar(
            "SELECT COUNT(*) FROM vw_monthly_mrr WHERE mrr <= 0 OR arpa <= 0")
        self.assertEqual(bad, 0)


if __name__ == "__main__":
    unittest.main()
