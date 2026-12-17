-- 10 Data Quality & ETL Reconciliation: schema
-- staging_orders mirrors a raw source extract: everything arrives as text,
-- nothing is trusted, and known defects (duplicates, nulls, invalid
-- amounts and dates, orphan customer keys) are present on purpose.
-- sql/05_transform.sql validates staging into orders_clean and sends every
-- rejected row to quarantine_orders with exactly one reason, so that
-- clean + quarantined always reconciles back to the source row count.

DROP TABLE IF EXISTS quarantine_orders;
DROP TABLE IF EXISTS orders_clean;
DROP TABLE IF EXISTS staging_orders;
DROP TABLE IF EXISTS etl_runs;
DROP TABLE IF EXISTS customers;

CREATE TABLE customers (
    customer_id   INTEGER PRIMARY KEY,
    customer_name TEXT NOT NULL,
    segment       TEXT NOT NULL CHECK (segment IN ('Consumer', 'SMB', 'Enterprise')),
    country       TEXT NOT NULL
);

CREATE TABLE etl_runs (
    run_id        INTEGER PRIMARY KEY,
    run_date      TEXT NOT NULL,  -- YYYY-MM-DD
    source_system TEXT NOT NULL
);

-- Raw landing table. Deliberately no constraints beyond the surrogate key:
-- a staging table must accept whatever the source sends.
CREATE TABLE staging_orders (
    staging_id  INTEGER PRIMARY KEY,
    run_id      INTEGER NOT NULL REFERENCES etl_runs (run_id),
    order_id    TEXT,  -- may be NULL or duplicated in the source
    customer_id TEXT,  -- may be NULL, non-numeric or an orphan key
    order_date  TEXT,  -- may be NULL or an invalid date
    amount      TEXT,  -- may be NULL, negative, zero or non-numeric
    status      TEXT,  -- may be outside the allowed set
    currency    TEXT
);

CREATE TABLE orders_clean (
    order_id    INTEGER PRIMARY KEY,
    customer_id INTEGER NOT NULL REFERENCES customers (customer_id),
    order_date  TEXT NOT NULL,  -- validated YYYY-MM-DD
    amount      REAL NOT NULL CHECK (amount > 0),
    status      TEXT NOT NULL CHECK (status IN ('Completed', 'Pending', 'Cancelled')),
    currency    TEXT NOT NULL,
    source_run_id INTEGER NOT NULL REFERENCES etl_runs (run_id),
    source_staging_id INTEGER NOT NULL UNIQUE
);

CREATE TABLE quarantine_orders (
    staging_id  INTEGER PRIMARY KEY,
    run_id      INTEGER NOT NULL REFERENCES etl_runs (run_id),
    order_id    TEXT,
    customer_id TEXT,
    order_date  TEXT,
    amount      TEXT,
    status      TEXT,
    currency    TEXT,
    quarantine_reason TEXT NOT NULL
);

CREATE INDEX idx_staging_run ON staging_orders (run_id);
CREATE INDEX idx_staging_order ON staging_orders (order_id);
CREATE INDEX idx_clean_run ON orders_clean (source_run_id);
CREATE INDEX idx_clean_customer ON orders_clean (customer_id);
CREATE INDEX idx_quarantine_run ON quarantine_orders (run_id);
CREATE INDEX idx_quarantine_reason ON quarantine_orders (quarantine_reason);
