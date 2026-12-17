-- Customer cohort & retention schema (SQLite dialect).
-- A customer's cohort is the calendar month they signed up. Only orders with
-- status = 'Completed' count as purchases or revenue anywhere in this project.
PRAGMA foreign_keys = ON;

DROP TABLE IF EXISTS orders;
DROP TABLE IF EXISTS customers;

CREATE TABLE customers (
    customer_id         INTEGER PRIMARY KEY,
    customer_name       TEXT NOT NULL,
    acquisition_channel TEXT NOT NULL CHECK (acquisition_channel IN
        ('Organic Search', 'Paid Search', 'Paid Social', 'Referral', 'Email', 'Affiliate')),
    region              TEXT NOT NULL CHECK (region IN
        ('North', 'South', 'East', 'West', 'Central')),
    signup_date         TEXT NOT NULL  -- ISO date YYYY-MM-DD
);

CREATE TABLE orders (
    order_id     INTEGER PRIMARY KEY,
    customer_id  INTEGER NOT NULL REFERENCES customers (customer_id),
    order_date   TEXT NOT NULL,        -- ISO date YYYY-MM-DD
    status       TEXT NOT NULL CHECK (status IN ('Completed', 'Cancelled', 'Refunded')),
    order_amount REAL NOT NULL CHECK (order_amount > 0)
);

CREATE INDEX idx_orders_customer_date ON orders (customer_id, order_date);
CREATE INDEX idx_orders_date_status   ON orders (order_date, status);
CREATE INDEX idx_customers_signup     ON customers (signup_date);
CREATE INDEX idx_customers_channel    ON customers (acquisition_channel);
