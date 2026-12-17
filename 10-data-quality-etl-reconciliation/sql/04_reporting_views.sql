-- 10 Data Quality & ETL Reconciliation: reporting views
-- Run after sql/05_transform.sql (the build script handles the order).
-- Data-quality checks below are measured independently on staging, so a
-- single bad row can fail several checks. Quarantine reasons, by contrast,
-- assign exactly one reason per rejected row (see 05_transform.sql).

DROP VIEW IF EXISTS vw_data_quality_checks;
DROP VIEW IF EXISTS vw_quarantine_summary;
DROP VIEW IF EXISTS vw_reconciliation;
DROP VIEW IF EXISTS vw_etl_run_trend;

-- One row per quality check: completeness, uniqueness, validity and
-- referential integrity over the raw staging table.
CREATE VIEW vw_data_quality_checks AS
WITH totals AS (SELECT COUNT(*) AS total_rows FROM staging_orders),
checks AS (
    SELECT 'completeness' AS dimension, 'order_id present' AS check_name,
           SUM(order_id IS NULL OR TRIM(order_id) = '') AS failed_rows
    FROM staging_orders
    UNION ALL
    SELECT 'completeness', 'customer_id present',
           SUM(customer_id IS NULL OR TRIM(customer_id) = '')
    FROM staging_orders
    UNION ALL
    SELECT 'completeness', 'order_date present',
           SUM(order_date IS NULL OR TRIM(order_date) = '')
    FROM staging_orders
    UNION ALL
    SELECT 'completeness', 'amount present',
           SUM(amount IS NULL OR TRIM(amount) = '')
    FROM staging_orders
    UNION ALL
    SELECT 'completeness', 'status present',
           SUM(status IS NULL OR TRIM(status) = '')
    FROM staging_orders
    UNION ALL
    SELECT 'uniqueness', 'order_id unique (extra duplicate rows)',
           (SELECT COUNT(*) FROM (
                SELECT order_id FROM staging_orders
                WHERE order_id IS NOT NULL AND TRIM(order_id) != ''
                GROUP BY order_id HAVING COUNT(*) > 1) d
            JOIN staging_orders s ON s.order_id = d.order_id)
           - (SELECT COUNT(*) FROM (
                SELECT order_id FROM staging_orders
                WHERE order_id IS NOT NULL AND TRIM(order_id) != ''
                GROUP BY order_id HAVING COUNT(*) > 1))
    UNION ALL
    SELECT 'validity', 'amount is a positive number',
           SUM(amount IS NULL OR TRIM(amount) = ''
               OR amount GLOB '*[^0-9.]*'
               OR (LENGTH(amount) - LENGTH(REPLACE(amount, '.', ''))) > 1
               OR CAST(amount AS REAL) <= 0)
    FROM staging_orders
    UNION ALL
    SELECT 'validity', 'order_date is a real YYYY-MM-DD date',
           SUM(order_date IS NULL OR date(order_date) IS NULL
               OR date(order_date) != order_date)
    FROM staging_orders
    UNION ALL
    SELECT 'validity', 'status in allowed set',
           SUM(status IS NULL
               OR status NOT IN ('Completed', 'Pending', 'Cancelled'))
    FROM staging_orders
    UNION ALL
    SELECT 'referential', 'customer_id exists in customers',
           SUM(customer_id IS NOT NULL AND TRIM(customer_id) != ''
               AND (customer_id GLOB '*[^0-9]*'
                    OR NOT EXISTS (
                        SELECT 1 FROM customers c
                        WHERE c.customer_id
                              = CAST(staging_orders.customer_id AS INTEGER))))
    FROM staging_orders
)
SELECT
    c.dimension,
    c.check_name,
    c.failed_rows,
    t.total_rows,
    ROUND(100.0 * c.failed_rows / t.total_rows, 2) AS fail_rate_pct,
    CASE WHEN c.failed_rows = 0 THEN 'PASS' ELSE 'FAIL' END AS result
FROM checks c
CROSS JOIN totals t;

-- Quarantined rows by reason, with share of all quarantined rows.
CREATE VIEW vw_quarantine_summary AS
SELECT
    quarantine_reason,
    COUNT(*) AS quarantined_rows,
    ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 1)
        AS share_of_quarantine_pct,
    COUNT(DISTINCT run_id) AS runs_affected
FROM quarantine_orders
GROUP BY quarantine_reason;

-- Source-vs-target reconciliation per ETL run. Row counts must match
-- exactly. Amounts reconcile over parseable numeric amounts (negative and
-- zero included, non-numeric excluded from all three sums equally).
CREATE VIEW vw_reconciliation AS
WITH source AS (
    SELECT
        run_id,
        COUNT(*) AS source_rows,
        ROUND(SUM(CASE
            WHEN amount IS NOT NULL AND TRIM(amount) != ''
                 AND amount NOT GLOB '*[^0-9.-]*'
                 AND (LENGTH(amount) - LENGTH(REPLACE(amount, '.', ''))) <= 1
                 AND amount NOT GLOB '*[^0-9]*-*'
            THEN CAST(amount AS REAL) ELSE 0 END), 2)
            AS source_parseable_amount
    FROM staging_orders
    GROUP BY run_id
),
clean AS (
    SELECT source_run_id AS run_id, COUNT(*) AS clean_rows,
           ROUND(SUM(amount), 2) AS clean_amount
    FROM orders_clean
    GROUP BY source_run_id
),
quarantine AS (
    SELECT
        run_id,
        COUNT(*) AS quarantined_rows,
        ROUND(SUM(CASE
            WHEN amount IS NOT NULL AND TRIM(amount) != ''
                 AND amount NOT GLOB '*[^0-9.-]*'
                 AND (LENGTH(amount) - LENGTH(REPLACE(amount, '.', ''))) <= 1
                 AND amount NOT GLOB '*[^0-9]*-*'
            THEN CAST(amount AS REAL) ELSE 0 END), 2)
            AS quarantine_parseable_amount
    FROM quarantine_orders
    GROUP BY run_id
)
SELECT
    r.run_id,
    r.run_date,
    s.source_rows,
    COALESCE(c.clean_rows, 0) AS clean_rows,
    COALESCE(q.quarantined_rows, 0) AS quarantined_rows,
    s.source_rows - COALESCE(c.clean_rows, 0)
        - COALESCE(q.quarantined_rows, 0) AS row_difference,
    s.source_parseable_amount,
    COALESCE(c.clean_amount, 0) AS clean_amount,
    COALESCE(q.quarantine_parseable_amount, 0)
        AS quarantine_parseable_amount,
    ROUND(s.source_parseable_amount - COALESCE(c.clean_amount, 0)
          - COALESCE(q.quarantine_parseable_amount, 0), 2)
        AS amount_difference
FROM etl_runs r
JOIN source s ON s.run_id = r.run_id
LEFT JOIN clean c ON c.run_id = r.run_id
LEFT JOIN quarantine q ON q.run_id = r.run_id;

-- Run-over-run quality trend: is the source getting cleaner or dirtier?
CREATE VIEW vw_etl_run_trend AS
WITH per_run AS (
    SELECT
        r.run_id,
        r.run_date,
        COUNT(s.staging_id) AS source_rows,
        SUM(q.staging_id IS NOT NULL) AS quarantined_rows
    FROM etl_runs r
    LEFT JOIN staging_orders s ON s.run_id = r.run_id
    LEFT JOIN quarantine_orders q ON q.staging_id = s.staging_id
    GROUP BY r.run_id, r.run_date
)
SELECT
    run_id,
    run_date,
    source_rows,
    source_rows - quarantined_rows AS clean_rows,
    quarantined_rows,
    ROUND(100.0 * quarantined_rows / source_rows, 2) AS quarantine_rate_pct,
    ROUND(100.0 - 100.0 * quarantined_rows / source_rows, 2)
        AS quality_score_pct,
    ROUND(100.0 * quarantined_rows / source_rows
          - LAG(100.0 * quarantined_rows / source_rows)
            OVER (ORDER BY run_date), 2) AS quarantine_rate_change_pp,
    SUM(source_rows) OVER (ORDER BY run_date) AS cumulative_source_rows,
    SUM(quarantined_rows) OVER (ORDER BY run_date)
        AS cumulative_quarantined_rows
FROM per_run;
