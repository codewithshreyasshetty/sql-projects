"""Sanity tests: the database builds, views reconcile, queries run.

Run with:  python3 -m unittest discover -s tests -v
       or:  python3 tests/test_queries.py
"""
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "scripts"))
from build_database import build  # noqa: E402


class TestCohortRetention(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tmp = tempfile.TemporaryDirectory()
        cls.conn = build(Path(cls.tmp.name) / "test_cohort.db")

    @classmethod
    def tearDownClass(cls):
        cls.conn.close()
        cls.tmp.cleanup()

    def scalar(self, sql):
        return self.conn.execute(sql).fetchone()[0]

    def test_seed_data_loaded(self):
        self.assertGreater(self.scalar("SELECT COUNT(*) FROM customers"), 500)
        self.assertEqual(
            self.scalar("SELECT COUNT(DISTINCT substr(signup_date, 1, 7)) FROM customers"), 12)
        self.assertGreater(self.scalar("SELECT COUNT(*) FROM orders"), 1500)

    def test_views_exist(self):
        views = {r[0] for r in self.conn.execute(
            "SELECT name FROM sqlite_master WHERE type = 'view'")}
        self.assertTrue({"vw_completed_orders", "vw_cohort_retention",
                         "vw_customer_ltv", "vw_channel_retention",
                         "vw_monthly_new_returning"} <= views)

    def test_only_completed_orders_count(self):
        view_orders = self.scalar("SELECT COUNT(*) FROM vw_completed_orders")
        completed = self.scalar("SELECT COUNT(*) FROM orders WHERE status = 'Completed'")
        self.assertEqual(view_orders, completed)
        self.assertLess(view_orders, self.scalar("SELECT COUNT(*) FROM orders"))

    def test_revenue_reconciles_across_views(self):
        orders_rev = self.scalar("SELECT ROUND(SUM(order_amount), 2) FROM vw_completed_orders")
        cohort_rev = self.scalar("SELECT ROUND(SUM(revenue), 2) FROM vw_cohort_retention")
        ltv_rev = self.scalar("SELECT ROUND(SUM(lifetime_revenue), 2) FROM vw_customer_ltv")
        monthly_rev = self.scalar(
            "SELECT ROUND(SUM(total_revenue), 2) FROM vw_monthly_new_returning")
        for other in (cohort_rev, ltv_rev, monthly_rev):
            self.assertAlmostEqual(orders_rev, other, places=1)

    def test_retention_is_a_valid_percentage_and_decays(self):
        lo, hi = self.conn.execute(
            "SELECT MIN(retention_pct), MAX(retention_pct) FROM vw_cohort_retention").fetchone()
        self.assertGreaterEqual(lo, 0)
        self.assertLessEqual(hi, 100)
        # Pooled month-0 activation must exceed month-6 retention.
        m0 = self.scalar("SELECT AVG(retention_pct) FROM vw_cohort_retention WHERE period_index = 0")
        m6 = self.scalar("SELECT AVG(retention_pct) FROM vw_cohort_retention WHERE period_index = 6")
        self.assertGreater(m0, m6)

    def test_cohort_sizes_sum_to_customers(self):
        cohort_total = self.scalar(
            "SELECT SUM(cohort_size) FROM (SELECT DISTINCT cohort_month, cohort_size "
            "FROM vw_cohort_retention)")
        self.assertEqual(cohort_total, self.scalar("SELECT COUNT(*) FROM customers"))

    def test_new_plus_returning_equals_total(self):
        bad = self.scalar(
            "SELECT COUNT(*) FROM vw_monthly_new_returning "
            "WHERE ABS(new_customer_revenue + returning_customer_revenue - total_revenue) > 0.02")
        self.assertEqual(bad, 0)

    def test_analysis_queries_all_run(self):
        sql = (ROOT / "sql" / "03_analysis_queries.sql").read_text(encoding="utf-8")
        statements = [s.strip() for s in sql.split(";\n") if "SELECT" in s.upper()]
        self.assertEqual(len(statements), 10)
        for stmt in statements:
            rows = self.conn.execute(stmt).fetchall()
            self.assertGreater(len(rows), 0)


if __name__ == "__main__":
    unittest.main()
