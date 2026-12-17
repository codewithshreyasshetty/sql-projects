-- Reporting views, including the rule-based fraud flag.
-- IMPORTANT: the scoring rule uses only transaction/account behaviour.
-- It never reads the is_fraud label; the label is used afterwards, in
-- vw_fraud_rule_performance, to measure precision and recall.

DROP VIEW IF EXISTS vw_account_risk;
DROP VIEW IF EXISTS vw_channel_fraud;
DROP VIEW IF EXISTS vw_fraud_rule_performance;
DROP VIEW IF EXISTS vw_txn_scored;

-- One row per transaction with behavioural features and a points score:
--   amount >= 3x account average : 2   amount >= 2x : 1
--   2+ earlier txns in prior 60m : 2   (velocity burst)
--   night-time (00:00-04:59)     : 1
--   city <> account home city    : 1
--   high-risk merchant category  : 1
-- Flagged for review when score >= 3 (see Q10 in the analysis queries
-- for the precision/recall trade-off at every threshold).
CREATE VIEW vw_txn_scored AS
WITH features AS (
    SELECT
        t.*,
        a.segment,
        a.home_city,
        AVG(t.amount_inr) OVER (PARTITION BY t.account_id) AS account_avg_amount,
        CAST(strftime('%H', t.txn_ts) AS INTEGER) AS txn_hour,
        (SELECT COUNT(*) FROM transactions p
          WHERE p.account_id = t.account_id
            AND p.txn_ts < t.txn_ts
            AND p.txn_ts >= datetime(t.txn_ts, '-60 minutes')) AS txns_prior_60m
    FROM transactions t
    JOIN accounts a ON a.account_id = t.account_id
)
SELECT
    *,
    ROUND(amount_inr / account_avg_amount, 2) AS amount_ratio,
    CASE WHEN amount_inr >= 3 * account_avg_amount THEN 2
         WHEN amount_inr >= 2 * account_avg_amount THEN 1 ELSE 0 END
      + CASE WHEN txns_prior_60m >= 2 THEN 2 ELSE 0 END
      + CASE WHEN txn_hour < 5 THEN 1 ELSE 0 END
      + CASE WHEN city <> home_city THEN 1 ELSE 0 END
      + CASE WHEN merchant_category IN
            ('Electronics','Gift Cards','Crypto','Jewellery') THEN 1 ELSE 0 END
        AS risk_score,
    CASE WHEN
        CASE WHEN amount_inr >= 3 * account_avg_amount THEN 2
             WHEN amount_inr >= 2 * account_avg_amount THEN 1 ELSE 0 END
      + CASE WHEN txns_prior_60m >= 2 THEN 2 ELSE 0 END
      + CASE WHEN txn_hour < 5 THEN 1 ELSE 0 END
      + CASE WHEN city <> home_city THEN 1 ELSE 0 END
      + CASE WHEN merchant_category IN
            ('Electronics','Gift Cards','Crypto','Jewellery') THEN 1 ELSE 0 END
        >= 3 THEN 1 ELSE 0 END AS is_flagged
FROM features;

-- Confusion matrix of the flag vs the injected labels, with
-- precision (of flagged, how many were fraud) and recall (of fraud,
-- how many were flagged).
CREATE VIEW vw_fraud_rule_performance AS
SELECT
    SUM(CASE WHEN is_flagged = 1 AND is_fraud = 1 THEN 1 ELSE 0 END) AS true_positives,
    SUM(CASE WHEN is_flagged = 1 AND is_fraud = 0 THEN 1 ELSE 0 END) AS false_positives,
    SUM(CASE WHEN is_flagged = 0 AND is_fraud = 1 THEN 1 ELSE 0 END) AS false_negatives,
    SUM(CASE WHEN is_flagged = 0 AND is_fraud = 0 THEN 1 ELSE 0 END) AS true_negatives,
    ROUND(100.0 * SUM(CASE WHEN is_flagged = 1 AND is_fraud = 1 THEN 1 ELSE 0 END)
          / NULLIF(SUM(is_flagged), 0), 1) AS precision_pct,
    ROUND(100.0 * SUM(CASE WHEN is_flagged = 1 AND is_fraud = 1 THEN 1 ELSE 0 END)
          / NULLIF(SUM(is_fraud), 0), 1) AS recall_pct
FROM vw_txn_scored;

-- Fraud exposure by channel.
CREATE VIEW vw_channel_fraud AS
SELECT
    channel,
    COUNT(*) AS transactions,
    SUM(is_fraud) AS fraud_txns,
    ROUND(100.0 * SUM(is_fraud) / COUNT(*), 2) AS fraud_rate_pct,
    ROUND(SUM(CASE WHEN is_fraud = 1 THEN amount_inr ELSE 0 END), 2) AS fraud_value_inr,
    SUM(is_flagged) AS flagged_txns
FROM vw_txn_scored
GROUP BY channel;

-- Per-account risk summary for investigation queues.
CREATE VIEW vw_account_risk AS
SELECT
    s.account_id,
    a.customer_name,
    a.segment,
    a.home_city,
    COUNT(*) AS transactions,
    SUM(s.is_fraud) AS fraud_txns,
    SUM(s.is_flagged) AS flagged_txns,
    MAX(s.risk_score) AS max_risk_score,
    ROUND(SUM(CASE WHEN s.is_fraud = 1 THEN s.amount_inr ELSE 0 END), 2) AS fraud_value_inr,
    ROUND(SUM(s.amount_inr), 2) AS total_value_inr
FROM vw_txn_scored s
JOIN accounts a ON a.account_id = s.account_id
GROUP BY s.account_id, a.customer_name, a.segment, a.home_city;
