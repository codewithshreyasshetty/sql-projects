"""Sanity tests: the database builds, views reconcile, queries run.

Run with:  python3 -m unittest discover -s tests -v
"""
import sqlite3
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "scripts"))
from build_database import build  # noqa: E402


class TestPortfolioQueries(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.conn = build(ROOT / "test_sales.db")

    @classmethod
    def tearDownClass(cls):
        cls.conn.close()
        (ROOT / "test_sales.db").unlink(missing_ok=True)

    def scalar(self, sql):
        return self.conn.execute(sql).fetchone()[0]

    def test_seed_data_loaded(self):
        self.assertEqual(self.scalar("SELECT COUNT(*) FROM customers"), 120)
        self.assertEqual(self.scalar("SELECT COUNT(*) FROM products"), 24)
        self.assertGreater(self.scalar("SELECT COUNT(*) FROM orders"), 800)

    def test_only_completed_orders_count_as_revenue(self):
        view_orders = self.scalar("SELECT COUNT(DISTINCT order_id) FROM vw_order_revenue")
        completed = self.scalar("SELECT COUNT(*) FROM orders WHERE status = 'Completed'")
        self.assertEqual(view_orders, completed)

    def test_views_reconcile(self):
        monthly = self.scalar("SELECT ROUND(SUM(revenue), 2) FROM vw_monthly_sales")
        category = self.scalar("SELECT ROUND(SUM(revenue), 2) FROM vw_category_performance")
        customer = self.scalar("SELECT ROUND(SUM(lifetime_revenue), 2) FROM vw_customer_summary")
        self.assertAlmostEqual(monthly, category, places=1)
        self.assertAlmostEqual(monthly, customer, places=1)

    def test_monthly_series_is_continuous_and_growing(self):
        months = [r[0] for r in self.conn.execute(
            "SELECT order_month FROM vw_monthly_sales ORDER BY order_month")]
        self.assertEqual(months[0], "2025-01")
        self.assertEqual(months[-1], "2026-11")
        self.assertEqual(len(months), 23)

    def test_analysis_queries_all_run(self):
        sql = (ROOT / "sql" / "03_analysis_queries.sql").read_text(encoding="utf-8")
        statements = [s.strip() for s in sql.split(";\n") if "SELECT" in s.upper()]
        self.assertEqual(len(statements), 10)
        for stmt in statements:
            rows = self.conn.execute(stmt).fetchall()
            self.assertGreater(len(rows), 0)


if __name__ == "__main__":
    unittest.main()
