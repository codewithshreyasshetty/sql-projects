-- 10 Data Quality & ETL Reconciliation: staging -> clean transform
-- Every staging row is classified exactly once. Valid rows land in
-- orders_clean with proper types. Invalid rows land in quarantine_orders
-- with a single reason: the first failed check in the precedence order
-- below. Because classification is exhaustive and mutually exclusive,
-- clean + quarantined always equals the staging row count, per run and
-- overall. The script is idempotent: it clears both targets first.

DELETE FROM orders_clean;
DELETE FROM quarantine_orders;

DROP VIEW IF EXISTS vw_staging_classified;

-- Classification view shared by both inserts (and handy for debugging:
-- SELECT * FROM vw_staging_classified WHERE quarantine_reason IS NOT NULL).
CREATE VIEW vw_staging_classified AS
WITH ranked AS (
    SELECT
        s.*,
        ROW_NUMBER() OVER (PARTITION BY s.order_id
                           ORDER BY s.staging_id) AS order_id_occurrence
    FROM staging_orders s
    WHERE s.order_id IS NOT NULL AND TRIM(s.order_id) != ''
),
classified AS (
    SELECT
        s.staging_id,
        s.run_id,
        s.order_id,
        s.customer_id,
        s.order_date,
        s.amount,
        s.status,
        s.currency,
        CASE
            WHEN s.order_id IS NULL OR TRIM(s.order_id) = ''
                THEN 'missing_order_id'
            WHEN s.order_id GLOB '*[^0-9]*'
                THEN 'invalid_order_id'
            WHEN r.order_id_occurrence > 1
                THEN 'duplicate_order_id'
            WHEN s.customer_id IS NULL OR TRIM(s.customer_id) = ''
                THEN 'missing_customer_id'
            WHEN s.customer_id GLOB '*[^0-9]*'
                 OR NOT EXISTS (
                     SELECT 1 FROM customers c
                     WHERE c.customer_id = CAST(s.customer_id AS INTEGER))
                THEN 'orphan_customer_id'
            WHEN s.order_date IS NULL
                 OR date(s.order_date) IS NULL
                 OR date(s.order_date) != s.order_date
                THEN 'invalid_order_date'
            WHEN s.amount IS NULL OR TRIM(s.amount) = ''
                 OR s.amount GLOB '*[^0-9.]*'
                 OR (LENGTH(s.amount) - LENGTH(REPLACE(s.amount, '.', ''))) > 1
                 OR CAST(s.amount AS REAL) <= 0
                THEN 'invalid_amount'
            WHEN s.status IS NULL
                 OR s.status NOT IN ('Completed', 'Pending', 'Cancelled')
                THEN 'invalid_status'
            ELSE NULL
        END AS quarantine_reason
    FROM staging_orders s
    LEFT JOIN ranked r ON r.staging_id = s.staging_id
)
SELECT * FROM classified;

INSERT INTO orders_clean (
    order_id, customer_id, order_date, amount, status, currency,
    source_run_id, source_staging_id
)
SELECT
    CAST(order_id AS INTEGER),
    CAST(customer_id AS INTEGER),
    order_date,
    CAST(amount AS REAL),
    status,
    COALESCE(NULLIF(TRIM(currency), ''), 'USD'),
    run_id,
    staging_id
FROM vw_staging_classified
WHERE quarantine_reason IS NULL;

INSERT INTO quarantine_orders (
    staging_id, run_id, order_id, customer_id, order_date, amount, status,
    currency, quarantine_reason
)
SELECT
    staging_id, run_id, order_id, customer_id, order_date, amount, status,
    currency, quarantine_reason
FROM vw_staging_classified
WHERE quarantine_reason IS NOT NULL;
