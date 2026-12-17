-- 10 Data Quality & ETL Reconciliation: analysis queries
-- Each numbered query answers one business question. Run after
-- 01_schema.sql, 02_seed_data.sql, 05_transform.sql and
-- 04_reporting_views.sql (the build script runs them in that order).

-- Q1. Overall data-quality scorecard: which checks fail, and how badly?
-- Checks are measured independently on staging, so one bad row can fail
-- several checks. This is the view to put in front of the source team.
SELECT dimension, check_name, failed_rows, total_rows, fail_rate_pct, result
FROM vw_data_quality_checks
ORDER BY fail_rate_pct DESC;

-- Q2. Why were rows quarantined? One reason per rejected row, ranked.
SELECT
    RANK() OVER (ORDER BY quarantined_rows DESC) AS reason_rank,
    quarantine_reason,
    quarantined_rows,
    share_of_quarantine_pct,
    runs_affected
FROM vw_quarantine_summary
ORDER BY quarantined_rows DESC;

-- Q3. Source-vs-target reconciliation per run: do row counts and
-- parseable amount sums tie out exactly between staging, clean and
-- quarantine? Any non-zero difference means rows were lost or invented.
SELECT run_id, run_date, source_rows, clean_rows, quarantined_rows,
       row_difference, source_parseable_amount, clean_amount,
       quarantine_parseable_amount, amount_difference
FROM vw_reconciliation
ORDER BY run_id;

-- Q4. ETL run trend: is source quality improving or degrading over time?
SELECT run_id, run_date, source_rows, clean_rows, quarantined_rows,
       quarantine_rate_pct, quality_score_pct, quarantine_rate_change_pp,
       cumulative_source_rows, cumulative_quarantined_rows
FROM vw_etl_run_trend
ORDER BY run_date;

-- Q5. Completeness profile: what share of each staging column is missing?
-- A sudden jump in one column usually means an upstream schema change.
SELECT
    COUNT(*) AS staging_rows,
    ROUND(100.0 * SUM(order_id IS NULL OR TRIM(order_id) = '')
          / COUNT(*), 2) AS order_id_missing_pct,
    ROUND(100.0 * SUM(customer_id IS NULL OR TRIM(customer_id) = '')
          / COUNT(*), 2) AS customer_id_missing_pct,
    ROUND(100.0 * SUM(order_date IS NULL OR TRIM(order_date) = '')
          / COUNT(*), 2) AS order_date_missing_pct,
    ROUND(100.0 * SUM(amount IS NULL OR TRIM(amount) = '')
          / COUNT(*), 2) AS amount_missing_pct,
    ROUND(100.0 * SUM(status IS NULL OR TRIM(status) = '')
          / COUNT(*), 2) AS status_missing_pct
FROM staging_orders;

-- Q6. Duplicate order ids: how many keys are duplicated, how many extra
-- rows do they create, and are duplicates replayed across runs?
WITH dup_keys AS (
    SELECT order_id, COUNT(*) AS occurrences,
           COUNT(DISTINCT run_id) AS runs_seen_in
    FROM staging_orders
    WHERE order_id IS NOT NULL AND TRIM(order_id) != ''
    GROUP BY order_id
    HAVING COUNT(*) > 1
)
SELECT
    COUNT(*) AS duplicated_order_ids,
    SUM(occurrences) AS rows_with_duplicated_key,
    SUM(occurrences - 1) AS extra_duplicate_rows,
    SUM(CASE WHEN runs_seen_in > 1 THEN 1 ELSE 0 END)
        AS keys_duplicated_across_runs,
    MAX(occurrences) AS max_occurrences_of_one_key
FROM dup_keys;

-- Q7. Orphan customer keys: which unknown customers keep arriving, and
-- how much (parseable) order value is stuck behind them?
SELECT
    customer_id AS orphan_customer_id,
    COUNT(*) AS quarantined_rows,
    ROUND(SUM(CASE WHEN amount NOT GLOB '*[^0-9.]*'
                    AND (LENGTH(amount)
                         - LENGTH(REPLACE(amount, '.', ''))) <= 1
                   THEN CAST(amount AS REAL) ELSE 0 END), 2)
        AS parseable_amount_stuck
FROM quarantine_orders
WHERE quarantine_reason = 'orphan_customer_id'
GROUP BY customer_id
ORDER BY quarantined_rows DESC, parseable_amount_stuck DESC
LIMIT 15;

-- Q8. What does the clean target actually contain? Revenue by month and
-- status, from validated rows only. Completed orders are the revenue line.
SELECT
    strftime('%Y-%m', order_date) AS order_month,
    status,
    COUNT(*) AS orders,
    ROUND(SUM(amount), 2) AS total_amount,
    ROUND(AVG(amount), 2) AS avg_order_amount
FROM orders_clean
GROUP BY order_month, status
ORDER BY order_month, status;

-- Q9. Clean data by customer segment (join to the customer dimension):
-- proof the clean table is analysis-ready, with no orphan keys left.
SELECT
    c.segment,
    COUNT(*) AS clean_orders,
    COUNT(DISTINCT o.customer_id) AS customers,
    ROUND(SUM(CASE WHEN o.status = 'Completed' THEN o.amount ELSE 0 END), 2)
        AS completed_revenue,
    ROUND(AVG(o.amount), 2) AS avg_order_amount
FROM orders_clean o
JOIN customers c ON c.customer_id = o.customer_id
GROUP BY c.segment
ORDER BY completed_revenue DESC;

-- Q10. Quarantine reasons by run (long format for a pivot or chart):
-- which defect is growing fastest?
SELECT
    r.run_date,
    q.quarantine_reason,
    COUNT(*) AS quarantined_rows,
    ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (PARTITION BY r.run_date), 1)
        AS share_of_run_quarantine_pct,
    COUNT(*) - LAG(COUNT(*)) OVER (
        PARTITION BY q.quarantine_reason ORDER BY r.run_date)
        AS change_vs_prev_run
FROM quarantine_orders q
JOIN etl_runs r ON r.run_id = q.run_id
GROUP BY r.run_date, q.quarantine_reason
ORDER BY r.run_date, quarantined_rows DESC;
