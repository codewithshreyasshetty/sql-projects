-- SQL Data Analyst Portfolio Project
-- Schema for a small e-commerce / retail sales dataset (SQLite dialect).
-- The same modelling ideas port directly to PostgreSQL / MySQL / SQL Server.

PRAGMA foreign_keys = ON;

DROP TABLE IF EXISTS order_items;
DROP TABLE IF EXISTS orders;
DROP TABLE IF EXISTS products;
DROP TABLE IF EXISTS customers;

CREATE TABLE customers (
    customer_id   INTEGER PRIMARY KEY,
    customer_name TEXT NOT NULL,
    segment       TEXT NOT NULL CHECK (segment IN ('Consumer', 'SMB', 'Enterprise')),
    region        TEXT NOT NULL CHECK (region IN ('North', 'South', 'East', 'West', 'Central')),
    signup_date   DATE NOT NULL
);

CREATE TABLE products (
    product_id   INTEGER PRIMARY KEY,
    product_name TEXT NOT NULL UNIQUE,
    category     TEXT NOT NULL,
    unit_price   REAL NOT NULL CHECK (unit_price > 0),
    unit_cost    REAL NOT NULL CHECK (unit_cost >= 0)
);

CREATE TABLE orders (
    order_id    INTEGER PRIMARY KEY,
    customer_id INTEGER NOT NULL REFERENCES customers (customer_id),
    order_date  DATE NOT NULL,
    channel     TEXT NOT NULL CHECK (channel IN ('Online', 'Retail', 'Partner')),
    status      TEXT NOT NULL CHECK (status IN ('Completed', 'Cancelled', 'Returned'))
);

CREATE TABLE order_items (
    order_id     INTEGER NOT NULL REFERENCES orders (order_id),
    product_id   INTEGER NOT NULL REFERENCES products (product_id),
    quantity     INTEGER NOT NULL CHECK (quantity > 0),
    discount_pct REAL NOT NULL DEFAULT 0 CHECK (discount_pct >= 0 AND discount_pct < 1),
    PRIMARY KEY (order_id, product_id)
);

CREATE INDEX idx_orders_customer_date ON orders (customer_id, order_date);
CREATE INDEX idx_orders_date_status   ON orders (order_date, status);
CREATE INDEX idx_items_product        ON order_items (product_id);
