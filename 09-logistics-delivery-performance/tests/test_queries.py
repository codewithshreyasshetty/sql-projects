"""Sanity and reconciliation tests for the logistics project.

Run with either:
    python3 -m unittest discover -s tests -v
    python3 tests/test_queries.py
Standard library only. Builds a throwaway database in a temp directory.
"""
import importlib.util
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
    lines = [ln for ln in text.splitlines() if not ln.strip().startswith("--")]
    return [q.strip() for q in "\n".join(lines).split(";") if q.strip()]


class TestLogistics(unittest.TestCase):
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
        self.assertTrue({"vw_shipment_performance", "vw_carrier_scorecard",
                         "vw_lane_performance",
                         "vw_monthly_delivery_trend"} <= views)

    def test_all_analysis_queries_execute_and_return_rows(self):
        queries = analysis_queries()
        self.assertGreaterEqual(len(queries), 8)
        for i, query in enumerate(queries, start=1):
            rows = self.conn.execute(query).fetchall()
            self.assertGreater(len(rows), 0, f"Q{i} returned no rows")

    def test_status_counts_reconcile_to_total(self):
        total, delivered, in_transit, lost = self.conn.execute("""
            SELECT COUNT(*), SUM(status = 'Delivered'),
                   SUM(status = 'In Transit'), SUM(status = 'Lost')
            FROM shipments""").fetchone()
        self.assertEqual(delivered + in_transit + lost, total)

    def test_on_time_only_defined_for_delivered(self):
        bad = self.scalar("""
            SELECT COUNT(*) FROM vw_shipment_performance
            WHERE (status = 'Delivered' AND on_time IS NULL)
               OR (status != 'Delivered' AND on_time IS NOT NULL)
               OR (status != 'Delivered' AND delivered_date IS NOT NULL)
        """)
        self.assertEqual(bad, 0)

    def test_dates_are_sane(self):
        bad = self.scalar("""
            SELECT COUNT(*) FROM shipments
            WHERE promised_date < ship_date
               OR (delivered_date IS NOT NULL AND delivered_date < ship_date)
        """)
        self.assertEqual(bad, 0)

    def test_carrier_and_lane_totals_reconcile(self):
        total = self.scalar("SELECT COUNT(*) FROM shipments")
        self.assertEqual(
            self.scalar("SELECT SUM(shipments) FROM vw_carrier_scorecard"),
            total)
        self.assertEqual(
            self.scalar("SELECT SUM(shipments) FROM vw_lane_performance"),
            total)
        self.assertEqual(
            self.scalar(
                "SELECT SUM(shipments) FROM vw_monthly_delivery_trend"),
            total)
        cost = self.scalar("SELECT ROUND(SUM(shipping_cost), 2) FROM shipments")
        self.assertAlmostEqual(
            self.scalar("SELECT ROUND(SUM(total_cost), 2) "
                        "FROM vw_carrier_scorecard"), cost, places=2)

    def test_rates_within_bounds(self):
        bad = self.scalar("""
            SELECT COUNT(*) FROM vw_carrier_scorecard
            WHERE on_time_pct < 0 OR on_time_pct > 100
               OR damage_rate_pct < 0 OR damage_rate_pct > 100
               OR exception_rate_pct < 0 OR exception_rate_pct > 100
               OR cost_per_kg <= 0
        """)
        self.assertEqual(bad, 0)

    def test_late_days_consistent_with_on_time(self):
        bad = self.scalar("""
            SELECT COUNT(*) FROM vw_shipment_performance
            WHERE status = 'Delivered'
              AND ((on_time = 1 AND late_days > 0)
                   OR (on_time = 0 AND late_days <= 0))
        """)
        self.assertEqual(bad, 0)


if __name__ == "__main__":
    unittest.main()
