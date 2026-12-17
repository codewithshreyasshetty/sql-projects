"""Tests for the banking fraud-signals project.

Run with:  python3 -m unittest discover -s tests -v
       or:  python3 tests/test_queries.py
"""
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "scripts"))
from build_database import build  # noqa: E402


class TestBankingFraud(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.conn = build(ROOT / "test_bank.db")

    @classmethod
    def tearDownClass(cls):
        cls.conn.close()
        (ROOT / "test_bank.db").unlink(missing_ok=True)

    def scalar(self, sql):
        return self.conn.execute(sql).fetchone()[0]

    def test_seed_data_loaded(self):
        self.assertEqual(self.scalar("SELECT COUNT(*) FROM accounts"), 250)
        self.assertGreater(self.scalar("SELECT COUNT(*) FROM transactions"), 5000)

    def test_fraud_is_a_small_labelled_minority(self):
        fraud = self.scalar("SELECT SUM(is_fraud) FROM transactions")
        total = self.scalar("SELECT COUNT(*) FROM transactions")
        self.assertGreater(fraud, 50)
        self.assertLess(100.0 * fraud / total, 5.0)

    def test_confusion_matrix_reconciles(self):
        tp, fp, fn, tn = self.conn.execute(
            "SELECT true_positives, false_positives, false_negatives, "
            "true_negatives FROM vw_fraud_rule_performance").fetchone()
        self.assertEqual(tp + fp + fn + tn,
                         self.scalar("SELECT COUNT(*) FROM transactions"))
        self.assertEqual(tp + fn,
                         self.scalar("SELECT SUM(is_fraud) FROM transactions"))
        self.assertEqual(tp + fp,
                         self.scalar("SELECT SUM(is_flagged) FROM vw_txn_scored"))

    def test_rule_beats_chance_by_a_wide_margin(self):
        precision, recall = self.conn.execute(
            "SELECT precision_pct, recall_pct FROM vw_fraud_rule_performance"
        ).fetchone()
        base_rate = self.scalar(
            "SELECT 100.0 * SUM(is_fraud) / COUNT(*) FROM transactions")
        self.assertGreater(precision, 10 * base_rate)
        self.assertGreater(recall, 50)

    def test_flag_matches_score_threshold(self):
        mismatches = self.scalar("""
            SELECT COUNT(*) FROM vw_txn_scored
            WHERE is_flagged <> CASE WHEN risk_score >= 3 THEN 1 ELSE 0 END""")
        self.assertEqual(mismatches, 0)
        out_of_range = self.scalar(
            "SELECT COUNT(*) FROM vw_txn_scored WHERE risk_score NOT BETWEEN 0 AND 7")
        self.assertEqual(out_of_range, 0)

    def test_channel_and_account_views_reconcile(self):
        self.assertEqual(
            self.scalar("SELECT SUM(fraud_txns) FROM vw_channel_fraud"),
            self.scalar("SELECT SUM(is_fraud) FROM transactions"))
        self.assertEqual(
            self.scalar("SELECT SUM(transactions) FROM vw_account_risk"),
            self.scalar("SELECT COUNT(*) FROM transactions"))

    def test_analysis_queries_all_run(self):
        sql = (ROOT / "sql" / "03_analysis_queries.sql").read_text(encoding="utf-8")
        statements = [s.strip() for s in sql.split(";\n") if "SELECT" in s.upper()]
        self.assertEqual(len(statements), 10)
        for stmt in statements:
            rows = self.conn.execute(stmt).fetchall()
            self.assertGreater(len(rows), 0)


if __name__ == "__main__":
    unittest.main()
