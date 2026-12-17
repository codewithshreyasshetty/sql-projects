"""Sanity and reconciliation tests for the ETL data-quality project.

Run with either:
    python3 -m unittest discover -s tests -v
    python3 tests/test_queries.py
Standard library only. Builds a throwaway database in a temp directory.
The core invariant: clean + quarantined reconciles exactly to staging,
overall and per ETL run, for both row counts and parseable amounts.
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


class TestEtlReconciliation(unittest.TestCase):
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
        self.assertTrue({"vw_data_quality_checks", "vw_quarantine_summary",
                         "vw_reconciliation", "vw_etl_run_trend",
                         "vw_staging_classified"} <= views)

    def test_all_analysis_queries_execute_and_return_rows(self):
        queries = analysis_queries()
        self.assertGreaterEqual(len(queries), 8)
        for i, query in enumerate(queries, start=1):
            rows = self.conn.execute(query).fetchall()
            self.assertGreater(len(rows), 0, f"Q{i} returned no rows")

    def test_clean_plus_quarantined_equals_staging(self):
        staging, clean, quarantined = self.conn.execute(
            "SELECT (SELECT COUNT(*) FROM staging_orders), "
            "       (SELECT COUNT(*) FROM orders_clean), "
            "       (SELECT COUNT(*) FROM quarantine_orders)").fetchone()
        self.assertEqual(clean + quarantined, staging)
        self.assertGreater(clean, 0)
        self.assertGreater(quarantined, 0)

    def test_reconciliation_per_run_is_exact(self):
        bad = self.scalar("""
            SELECT COUNT(*) FROM vw_reconciliation
            WHERE row_difference != 0 OR ABS(amount_difference) > 0.01
        """)
        self.assertEqual(bad, 0)

    def test_every_staging_row_classified_exactly_once(self):
        # No staging id appears in both targets, and none is missing.
        overlap = self.scalar("""
            SELECT COUNT(*) FROM orders_clean c
            JOIN quarantine_orders q
              ON q.staging_id = c.source_staging_id
        """)
        self.assertEqual(overlap, 0)
        unaccounted = self.scalar("""
            SELECT COUNT(*) FROM staging_orders s
            WHERE NOT EXISTS (SELECT 1 FROM orders_clean c
                              WHERE c.source_staging_id = s.staging_id)
              AND NOT EXISTS (SELECT 1 FROM quarantine_orders q
                              WHERE q.staging_id = s.staging_id)
        """)
        self.assertEqual(unaccounted, 0)

    def test_clean_table_is_actually_clean(self):
        dup_keys = self.scalar("""
            SELECT COUNT(*) FROM (
                SELECT order_id FROM orders_clean
                GROUP BY order_id HAVING COUNT(*) > 1)
        """)
        self.assertEqual(dup_keys, 0)
        orphans = self.scalar("""
            SELECT COUNT(*) FROM orders_clean o
            LEFT JOIN customers c ON c.customer_id = o.customer_id
            WHERE c.customer_id IS NULL
        """)
        self.assertEqual(orphans, 0)
        invalid = self.scalar("""
            SELECT COUNT(*) FROM orders_clean
            WHERE amount <= 0
               OR date(order_date) IS NULL
               OR date(order_date) != order_date
               OR status NOT IN ('Completed', 'Pending', 'Cancelled')
        """)
        self.assertEqual(invalid, 0)

    def test_quarantine_reasons_are_known_and_complete(self):
        unknown = self.scalar("""
            SELECT COUNT(*) FROM quarantine_orders
            WHERE quarantine_reason NOT IN (
                'missing_order_id', 'invalid_order_id', 'duplicate_order_id',
                'missing_customer_id', 'orphan_customer_id',
                'invalid_order_date', 'invalid_amount', 'invalid_status')
        """)
        self.assertEqual(unknown, 0)
        # Summary view must account for every quarantined row.
        self.assertEqual(
            self.scalar("SELECT SUM(quarantined_rows) "
                        "FROM vw_quarantine_summary"),
            self.scalar("SELECT COUNT(*) FROM quarantine_orders"))

    def test_quality_checks_cover_all_dimensions(self):
        dims = {r[0] for r in self.conn.execute(
            "SELECT DISTINCT dimension FROM vw_data_quality_checks")}
        self.assertEqual(
            dims, {"completeness", "uniqueness", "validity", "referential"})
        bad = self.scalar("""
            SELECT COUNT(*) FROM vw_data_quality_checks
            WHERE failed_rows < 0 OR failed_rows > total_rows
               OR fail_rate_pct < 0 OR fail_rate_pct > 100
        """)
        self.assertEqual(bad, 0)

    def test_transform_is_idempotent(self):
        before = self.conn.execute(
            "SELECT (SELECT COUNT(*) FROM orders_clean), "
            "       (SELECT COUNT(*) FROM quarantine_orders)").fetchone()
        self.conn.executescript(
            (ROOT / "sql" / "05_transform.sql").read_text(encoding="utf-8"))
        after = self.conn.execute(
            "SELECT (SELECT COUNT(*) FROM orders_clean), "
            "       (SELECT COUNT(*) FROM quarantine_orders)").fetchone()
        self.assertEqual(before, after)


if __name__ == "__main__":
    unittest.main()
