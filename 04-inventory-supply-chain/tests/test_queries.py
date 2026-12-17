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


class TestInventorySupplyChain(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tmp = tempfile.TemporaryDirectory()
        cls.conn = build(Path(cls.tmp.name) / "test_inventory.db")

    @classmethod
    def tearDownClass(cls):
        cls.conn.close()
        cls.tmp.cleanup()

    def scalar(self, sql):
        return self.conn.execute(sql).fetchone()[0]

    def test_seed_data_loaded(self):
        self.assertEqual(self.scalar("SELECT COUNT(*) FROM products"), 60)
        self.assertEqual(self.scalar("SELECT COUNT(*) FROM warehouses"), 4)
        self.assertEqual(self.scalar("SELECT COUNT(*) FROM suppliers"), 8)
        self.assertEqual(self.scalar("SELECT COUNT(*) FROM inventory"), 240)
        self.assertGreater(self.scalar("SELECT COUNT(*) FROM stock_movements"), 2000)

    def test_views_exist(self):
        views = {r[0] for r in self.conn.execute(
            "SELECT name FROM sqlite_master WHERE type = 'view'")}
        self.assertTrue({"vw_product_demand", "vw_product_inventory",
                         "vw_warehouse_utilisation", "vw_reorder_alerts",
                         "vw_supplier_performance"} <= views)

    def test_movement_signs(self):
        self.assertEqual(self.scalar(
            "SELECT COUNT(*) FROM stock_movements "
            "WHERE (movement_type = 'Sale' AND quantity_change >= 0) "
            "OR (movement_type IN ('Restock', 'Return') AND quantity_change <= 0)"), 0)

    def test_units_sold_reconciles(self):
        from_movements = self.scalar(
            "SELECT SUM(-quantity_change) FROM stock_movements WHERE movement_type = 'Sale'")
        from_view = self.scalar("SELECT SUM(units_sold) FROM vw_product_inventory")
        self.assertEqual(from_movements, from_view)

    def test_stock_value_reconciles(self):
        by_product = self.scalar(
            "SELECT ROUND(SUM(stock_value_at_cost), 2) FROM vw_product_inventory")
        by_warehouse = self.scalar(
            "SELECT ROUND(SUM(stock_value_at_cost), 2) FROM vw_warehouse_utilisation")
        self.assertAlmostEqual(by_product, by_warehouse, places=1)
        units = self.scalar("SELECT SUM(quantity_on_hand) FROM inventory")
        self.assertEqual(units, self.scalar("SELECT SUM(units_on_hand) FROM vw_product_inventory"))

    def test_abc_classes_partition_revenue(self):
        classes = {r[0] for r in self.conn.execute(
            "SELECT DISTINCT abc_class FROM vw_product_inventory")}
        self.assertEqual(classes, {"A", "B", "C"})
        a_share = self.scalar(
            "SELECT 100.0 * SUM(sales_revenue) / (SELECT SUM(sales_revenue) "
            "FROM vw_product_inventory) FROM vw_product_inventory WHERE abc_class = 'A'")
        # A is defined by cumulative share <= 70%, so its total share is near 70%.
        self.assertGreater(a_share, 55)
        self.assertLessEqual(a_share, 75)

    def test_days_of_cover_definition(self):
        bad = self.scalar(
            "SELECT COUNT(*) FROM vw_product_inventory WHERE avg_daily_demand > 0 "
            "AND ABS(days_of_cover - units_on_hand / avg_daily_demand) > 0.2")
        self.assertEqual(bad, 0)
        self.assertEqual(self.scalar(
            "SELECT COUNT(*) FROM vw_product_inventory "
            "WHERE avg_daily_demand = 0 AND days_of_cover IS NOT NULL"), 0)

    def test_reorder_alerts_are_genuine(self):
        self.assertGreater(self.scalar("SELECT COUNT(*) FROM vw_reorder_alerts"), 0)
        self.assertEqual(self.scalar(
            "SELECT COUNT(*) FROM vw_reorder_alerts "
            "WHERE quantity_on_hand > reorder_point"), 0)

    def test_warehouse_utilisation_bounds(self):
        lo, hi = self.conn.execute(
            "SELECT MIN(utilisation_pct), MAX(utilisation_pct) "
            "FROM vw_warehouse_utilisation").fetchone()
        self.assertGreater(lo, 0)
        self.assertLessEqual(hi, 100)

    def test_supplier_lead_times(self):
        bad = self.scalar(
            "SELECT COUNT(*) FROM purchase_orders WHERE received_date IS NOT NULL "
            "AND received_date <= order_date")
        self.assertEqual(bad, 0)
        self.assertEqual(self.scalar(
            "SELECT SUM(received_orders) + SUM(in_transit_orders) "
            "FROM vw_supplier_performance"),
            self.scalar("SELECT COUNT(*) FROM purchase_orders"))

    def test_analysis_queries_all_run(self):
        sql = (ROOT / "sql" / "03_analysis_queries.sql").read_text(encoding="utf-8")
        statements = [s.strip() for s in sql.split(";\n") if "SELECT" in s.upper()]
        self.assertEqual(len(statements), 10)
        for stmt in statements:
            rows = self.conn.execute(stmt).fetchall()
            self.assertGreater(len(rows), 0)


if __name__ == "__main__":
    unittest.main()
