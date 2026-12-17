"""Tests for the HR analytics project.

Run with:  python3 -m unittest discover -s tests -v
       or:  python3 tests/test_queries.py
"""
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "scripts"))
from build_database import build  # noqa: E402


class TestHrAnalytics(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.conn = build(ROOT / "test_hr.db")

    @classmethod
    def tearDownClass(cls):
        cls.conn.close()
        (ROOT / "test_hr.db").unlink(missing_ok=True)

    def scalar(self, sql):
        return self.conn.execute(sql).fetchone()[0]

    def test_seed_data_loaded(self):
        self.assertEqual(self.scalar("SELECT COUNT(*) FROM employees"), 600)
        self.assertEqual(self.scalar(
            "SELECT COUNT(DISTINCT department) FROM employees"), 6)

    def test_leavers_and_active_reconcile(self):
        total = self.scalar("SELECT COUNT(*) FROM employees")
        leavers = self.scalar("SELECT SUM(is_leaver) FROM vw_employee_enriched")
        active = self.scalar(
            "SELECT COUNT(*) FROM employees WHERE exit_date IS NULL")
        self.assertEqual(leavers + active, total)
        dept_leavers = self.scalar(
            "SELECT SUM(leavers) FROM vw_department_attrition")
        self.assertEqual(dept_leavers, leavers)

    def test_headcount_view_closes_at_active_count(self):
        closing = self.scalar(
            "SELECT closing_headcount FROM vw_monthly_headcount "
            "ORDER BY month DESC LIMIT 1")
        active = self.scalar(
            "SELECT COUNT(*) FROM employees WHERE exit_date IS NULL")
        self.assertEqual(closing, active)
        months = self.scalar("SELECT COUNT(*) FROM vw_monthly_headcount")
        self.assertEqual(months, 84)  # 2018-01 .. 2024-12

    def test_attrition_rates_are_sane(self):
        rate = self.scalar(
            "SELECT 100.0 * SUM(is_leaver) / COUNT(*) FROM vw_employee_enriched")
        self.assertGreater(rate, 5)
        self.assertLess(rate, 50)
        for (pct,) in self.conn.execute(
                "SELECT attrition_pct FROM vw_department_attrition"):
            self.assertTrue(0 <= pct <= 100)

    def test_every_non_manager_has_a_manager_in_same_department(self):
        orphans = self.scalar("""
            SELECT COUNT(*) FROM employees e
            JOIN employees m ON m.employee_id = e.manager_id
            WHERE m.department <> e.department""")
        self.assertEqual(orphans, 0)
        spans = self.scalar("SELECT SUM(total_reports) FROM vw_manager_span")
        with_manager = self.scalar(
            "SELECT COUNT(*) FROM employees WHERE manager_id IS NOT NULL")
        self.assertEqual(spans, with_manager)

    def test_tenure_bands_cover_everyone(self):
        banded = self.scalar("""
            SELECT COUNT(*) FROM vw_employee_enriched
            WHERE tenure_band IN ('<1 year','1-2 years','2-4 years','4+ years')""")
        self.assertEqual(banded, 600)
        negative = self.scalar(
            "SELECT COUNT(*) FROM vw_employee_enriched WHERE tenure_years < 0")
        self.assertEqual(negative, 0)

    def test_analysis_queries_all_run(self):
        sql = (ROOT / "sql" / "03_analysis_queries.sql").read_text(encoding="utf-8")
        statements = [s.strip() for s in sql.split(";\n") if "SELECT" in s.upper()]
        self.assertEqual(len(statements), 10)
        for stmt in statements:
            rows = self.conn.execute(stmt).fetchall()
            self.assertGreater(len(rows), 0)


if __name__ == "__main__":
    unittest.main()
