"""Tests for the healthcare operations project.

Run with:  python3 -m unittest discover -s tests -v
       or:  python3 tests/test_queries.py
"""
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "scripts"))
from build_database import build  # noqa: E402


class TestHealthcareOps(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.conn = build(ROOT / "test_health.db")

    @classmethod
    def tearDownClass(cls):
        cls.conn.close()
        (ROOT / "test_health.db").unlink(missing_ok=True)

    def scalar(self, sql):
        return self.conn.execute(sql).fetchone()[0]

    def test_seed_data_loaded(self):
        self.assertEqual(self.scalar("SELECT COUNT(*) FROM patients"), 900)
        self.assertEqual(self.scalar("SELECT COUNT(*) FROM doctors"), 30)
        self.assertEqual(self.scalar("SELECT COUNT(*) FROM appointments"), 6000)

    def test_statuses_reconcile_everywhere(self):
        total = self.scalar("SELECT COUNT(*) FROM appointments")
        by_status = self.scalar("""
            SELECT SUM(status = 'Completed') + SUM(status = 'NoShow')
                 + SUM(status = 'Cancelled') FROM appointments""")
        self.assertEqual(by_status, total)
        self.assertEqual(self.scalar(
            "SELECT SUM(appointments) FROM vw_department_ops"), total)
        self.assertEqual(self.scalar(
            "SELECT SUM(appointments) FROM vw_monthly_ops"), total)
        self.assertEqual(self.scalar(
            "SELECT SUM(appointments) FROM vw_doctor_workload"), total)

    def test_no_show_rate_definition(self):
        completed = self.scalar(
            "SELECT COUNT(*) FROM appointments WHERE status = 'Completed'")
        no_shows = self.scalar(
            "SELECT COUNT(*) FROM appointments WHERE status = 'NoShow'")
        expected = round(100.0 * no_shows / (completed + no_shows), 1)
        dept_weighted = self.scalar("""
            SELECT ROUND(100.0 * SUM(no_shows) / SUM(completed + no_shows), 1)
            FROM vw_department_ops""")
        self.assertAlmostEqual(expected, dept_weighted, places=1)
        self.assertTrue(5 < expected < 35)

    def test_wait_minutes_only_for_completed(self):
        bad = self.scalar("""
            SELECT COUNT(*) FROM appointments
            WHERE (status = 'Completed') <> (wait_minutes IS NOT NULL)""")
        self.assertEqual(bad, 0)

    def test_lead_time_bands_cover_everyone_and_are_ordered(self):
        banded = self.scalar("""
            SELECT COUNT(*) FROM vw_appointment_enriched
            WHERE lead_time_band IN ('0-1 days','2-7 days','8-14 days','15+ days')""")
        self.assertEqual(banded, 6000)
        self.assertEqual(self.scalar(
            "SELECT COUNT(*) FROM vw_appointment_enriched WHERE lead_days < 0"), 0)

    def test_doctor_departments_match_appointments(self):
        mismatches = self.scalar("""
            SELECT COUNT(*) FROM appointments a
            JOIN doctors d ON d.doctor_id = a.doctor_id
            WHERE d.department <> a.department""")
        self.assertEqual(mismatches, 0)

    def test_analysis_queries_all_run(self):
        sql = (ROOT / "sql" / "03_analysis_queries.sql").read_text(encoding="utf-8")
        statements = [s.strip() for s in sql.split(";\n") if "SELECT" in s.upper()]
        self.assertEqual(len(statements), 10)
        for stmt in statements:
            rows = self.conn.execute(stmt).fetchall()
            self.assertGreater(len(rows), 0)


if __name__ == "__main__":
    unittest.main()
