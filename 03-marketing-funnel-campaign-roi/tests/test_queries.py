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


class TestMarketingFunnel(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tmp = tempfile.TemporaryDirectory()
        cls.conn = build(Path(cls.tmp.name) / "test_marketing.db")

    @classmethod
    def tearDownClass(cls):
        cls.conn.close()
        cls.tmp.cleanup()

    def scalar(self, sql):
        return self.conn.execute(sql).fetchone()[0]

    def test_seed_data_loaded(self):
        self.assertEqual(self.scalar("SELECT COUNT(*) FROM campaigns"), 30)
        self.assertEqual(self.scalar("SELECT COUNT(DISTINCT channel) FROM campaigns"), 6)
        self.assertGreater(self.scalar("SELECT COUNT(*) FROM leads"), 2000)

    def test_views_exist(self):
        views = {r[0] for r in self.conn.execute(
            "SELECT name FROM sqlite_master WHERE type = 'view'")}
        self.assertTrue({"vw_lead_funnel", "vw_campaign_performance",
                         "vw_funnel_by_channel"} <= views)

    def test_funnel_is_monotonic(self):
        # Nobody reaches a later stage without the earlier timestamps.
        bad = self.scalar(
            "SELECT COUNT(*) FROM leads WHERE "
            "(customer_date IS NOT NULL AND opportunity_date IS NULL) OR "
            "(opportunity_date IS NOT NULL AND demo_date IS NULL) OR "
            "(demo_date IS NOT NULL AND qualified_date IS NULL)")
        self.assertEqual(bad, 0)
        leads, qualified, demos, opps, customers = self.conn.execute(
            "SELECT COUNT(*), SUM(is_qualified), SUM(is_demo), "
            "SUM(is_opportunity), SUM(is_customer) FROM vw_lead_funnel").fetchone()
        self.assertTrue(leads >= qualified >= demos >= opps >= customers > 0)

    def test_revenue_only_for_customers(self):
        self.assertEqual(self.scalar(
            "SELECT COUNT(*) FROM leads WHERE customer_date IS NULL AND revenue <> 0"), 0)
        self.assertGreater(self.scalar(
            "SELECT MIN(revenue) FROM leads WHERE customer_date IS NOT NULL"), 0)

    def test_campaign_and_channel_views_reconcile(self):
        for col in ("leads", "customers"):
            from_campaigns = self.scalar(f"SELECT SUM({col}) FROM vw_campaign_performance")
            from_channels = self.scalar(f"SELECT SUM({col}) FROM vw_funnel_by_channel")
            self.assertEqual(from_campaigns, from_channels)
        rev_campaigns = self.scalar("SELECT ROUND(SUM(revenue), 2) FROM vw_campaign_performance")
        rev_leads = self.scalar("SELECT ROUND(SUM(revenue), 2) FROM vw_lead_funnel")
        self.assertAlmostEqual(rev_campaigns, rev_leads, places=1)

    def test_cac_and_roas_definitions(self):
        spend = self.scalar("SELECT SUM(spend) FROM campaigns")
        customers = self.scalar("SELECT SUM(is_customer) FROM vw_lead_funnel")
        revenue = self.scalar("SELECT SUM(revenue) FROM vw_lead_funnel")
        # Blended CAC / ROAS recomputed from raw tables must be sane.
        self.assertGreater(spend / customers, 0)
        self.assertGreater(revenue / spend, 1)
        # Per-campaign CAC x customers = spend wherever customers exist.
        bad = self.scalar(
            "SELECT COUNT(*) FROM vw_campaign_performance "
            "WHERE customers > 0 AND ABS(cac * customers - spend) > customers")
        self.assertEqual(bad, 0)

    def test_stage_timestamps_in_order(self):
        bad = self.scalar(
            "SELECT COUNT(*) FROM leads WHERE "
            "(qualified_date IS NOT NULL AND qualified_date < lead_date) OR "
            "(customer_date IS NOT NULL AND customer_date < opportunity_date)")
        self.assertEqual(bad, 0)
        self.assertGreater(self.scalar(
            "SELECT AVG(days_to_convert) FROM vw_lead_funnel WHERE is_customer = 1"), 0)

    def test_analysis_queries_all_run(self):
        sql = (ROOT / "sql" / "03_analysis_queries.sql").read_text(encoding="utf-8")
        statements = [s.strip() for s in sql.split(";\n") if "SELECT" in s.upper()]
        self.assertEqual(len(statements), 10)
        for stmt in statements:
            rows = self.conn.execute(stmt).fetchall()
            self.assertGreater(len(rows), 0)


if __name__ == "__main__":
    unittest.main()
