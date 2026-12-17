-- Analysis queries: banking transactions & fraud signals.
-- Run 01_schema.sql, 02_seed_data.sql and 04_reporting_views.sql first.
-- Data is synthetic with injected, labelled fraud patterns (see seed file).
-- The flagging rule never uses the label; labels only score the rule.

-- Q1. How big is the fraud problem overall: count, rate and value at risk?
--     (conditional aggregation)
SELECT
    COUNT(*) AS transactions,
    SUM(is_fraud) AS fraud_txns,
    ROUND(100.0 * SUM(is_fraud) / COUNT(*), 2) AS fraud_rate_pct,
    ROUND(SUM(amount_inr), 2) AS total_value_inr,
    ROUND(SUM(CASE WHEN is_fraud = 1 THEN amount_inr ELSE 0 END), 2) AS fraud_value_inr,
    ROUND(100.0 * SUM(CASE WHEN is_fraud = 1 THEN amount_inr ELSE 0 END)
          / SUM(amount_inr), 2) AS fraud_value_share_pct
FROM transactions;

-- Q2. How well does the rule-based flag perform against the labels?
--     Precision = flagged that were fraud; recall = fraud that was flagged.
SELECT * FROM vw_fraud_rule_performance;

-- Q3. Which channels carry the fraud? (segmentation, RANK)
SELECT
    channel,
    transactions,
    fraud_txns,
    fraud_rate_pct,
    fraud_value_inr,
    RANK() OVER (ORDER BY fraud_rate_pct DESC) AS fraud_rate_rank
FROM vw_channel_fraud
ORDER BY fraud_rate_pct DESC;

-- Q4. Which merchant categories are riskiest? (segmentation with a
--     minimum-volume guard so tiny categories do not dominate)
SELECT
    merchant_category,
    COUNT(*) AS transactions,
    SUM(is_fraud) AS fraud_txns,
    ROUND(100.0 * SUM(is_fraud) / COUNT(*), 2) AS fraud_rate_pct,
    ROUND(AVG(amount_inr), 2) AS avg_amount_inr
FROM transactions
GROUP BY merchant_category
HAVING COUNT(*) >= 20
ORDER BY fraud_rate_pct DESC;

-- Q5. Which accounts should investigators look at first?
--     (ranking; flagged volume plus confirmed fraud value)
SELECT
    account_id,
    customer_name,
    segment,
    home_city,
    transactions,
    fraud_txns,
    flagged_txns,
    max_risk_score,
    fraud_value_inr,
    RANK() OVER (ORDER BY fraud_value_inr DESC) AS fraud_value_rank
FROM vw_account_risk
WHERE flagged_txns > 0 OR fraud_txns > 0
ORDER BY fraud_value_inr DESC
LIMIT 15;

-- Q6. How strongly do the individual signals separate fraud from legit?
--     Each signal's fraud rate shows why it earns points in the rule.
--     (feature analysis with UNION ALL)
SELECT 'night_time_00_04' AS signal, COUNT(*) AS txns, SUM(is_fraud) AS fraud_txns,
       ROUND(100.0 * SUM(is_fraud) / COUNT(*), 2) AS fraud_rate_pct
FROM vw_txn_scored WHERE txn_hour < 5
UNION ALL
SELECT 'new_city', COUNT(*), SUM(is_fraud),
       ROUND(100.0 * SUM(is_fraud) / COUNT(*), 2)
FROM vw_txn_scored WHERE city <> home_city
UNION ALL
SELECT 'amount_3x_account_avg', COUNT(*), SUM(is_fraud),
       ROUND(100.0 * SUM(is_fraud) / COUNT(*), 2)
FROM vw_txn_scored WHERE amount_ratio >= 3
UNION ALL
SELECT 'velocity_2plus_prior_60m', COUNT(*), SUM(is_fraud),
       ROUND(100.0 * SUM(is_fraud) / COUNT(*), 2)
FROM vw_txn_scored WHERE txns_prior_60m >= 2
UNION ALL
SELECT 'high_risk_category', COUNT(*), SUM(is_fraud),
       ROUND(100.0 * SUM(is_fraud) / COUNT(*), 2)
FROM vw_txn_scored
WHERE merchant_category IN ('Electronics','Gift Cards','Crypto','Jewellery')
ORDER BY fraud_rate_pct DESC;

-- Q7. What does fraud look like by hour of day? (time analysis)
SELECT
    txn_hour,
    COUNT(*) AS transactions,
    SUM(is_fraud) AS fraud_txns,
    ROUND(100.0 * SUM(is_fraud) / COUNT(*), 2) AS fraud_rate_pct
FROM vw_txn_scored
GROUP BY txn_hour
ORDER BY txn_hour;

-- Q8. Is fraud growing month to month? (time analysis, LAG)
WITH monthly AS (
    SELECT strftime('%Y-%m', txn_ts) AS month,
           COUNT(*) AS transactions,
           SUM(is_fraud) AS fraud_txns,
           ROUND(SUM(CASE WHEN is_fraud = 1 THEN amount_inr ELSE 0 END), 2) AS fraud_value_inr
    FROM transactions
    GROUP BY month
)
SELECT
    month,
    transactions,
    fraud_txns,
    fraud_value_inr,
    fraud_txns - LAG(fraud_txns) OVER (ORDER BY month) AS fraud_txn_change_mom
FROM monthly
ORDER BY month;

-- Q9. How do fraud amounts compare with legitimate amounts per segment?
--     (join, conditional averages)
SELECT
    a.segment,
    COUNT(*) AS transactions,
    SUM(t.is_fraud) AS fraud_txns,
    ROUND(AVG(CASE WHEN t.is_fraud = 0 THEN t.amount_inr END), 2) AS avg_legit_amount_inr,
    ROUND(AVG(CASE WHEN t.is_fraud = 1 THEN t.amount_inr END), 2) AS avg_fraud_amount_inr
FROM transactions t
JOIN accounts a ON a.account_id = t.account_id
GROUP BY a.segment
ORDER BY avg_fraud_amount_inr DESC;

-- Q10. What would different flagging thresholds trade off? Precision and
--      recall at every possible score cut-off. (threshold sweep, CTE)
WITH thresholds(threshold) AS (
    SELECT 2 UNION ALL SELECT 3 UNION ALL SELECT 4
    UNION ALL SELECT 5 UNION ALL SELECT 6
)
SELECT
    th.threshold,
    SUM(CASE WHEN s.risk_score >= th.threshold THEN 1 ELSE 0 END) AS flagged,
    ROUND(100.0 * SUM(CASE WHEN s.risk_score >= th.threshold AND s.is_fraud = 1 THEN 1 ELSE 0 END)
          / NULLIF(SUM(CASE WHEN s.risk_score >= th.threshold THEN 1 ELSE 0 END), 0), 1)
        AS precision_pct,
    ROUND(100.0 * SUM(CASE WHEN s.risk_score >= th.threshold AND s.is_fraud = 1 THEN 1 ELSE 0 END)
          / SUM(s.is_fraud), 1) AS recall_pct
FROM thresholds th
CROSS JOIN vw_txn_scored s
GROUP BY th.threshold
ORDER BY th.threshold;
