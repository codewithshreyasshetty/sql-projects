-- Inventory & supply chain schema (SQLite dialect).
-- inventory is the stock snapshot as of 2026-06-30. stock_movements covers
-- Jan-Jun 2026 and is the demand history used for velocity / days-of-cover.
-- quantity_change is signed: sales are negative, restocks and returns positive.
PRAGMA foreign_keys = ON;

DROP TABLE IF EXISTS purchase_orders;
DROP TABLE IF EXISTS stock_movements;
DROP TABLE IF EXISTS inventory;
DROP TABLE IF EXISTS products;
DROP TABLE IF EXISTS warehouses;
DROP TABLE IF EXISTS suppliers;

CREATE TABLE suppliers (
    supplier_id          INTEGER PRIMARY KEY,
    supplier_name        TEXT NOT NULL,
    country              TEXT NOT NULL,
    promised_lead_days   INTEGER NOT NULL CHECK (promised_lead_days > 0)
);

CREATE TABLE warehouses (
    warehouse_id   INTEGER PRIMARY KEY,
    warehouse_name TEXT NOT NULL,
    city           TEXT NOT NULL,
    capacity_units INTEGER NOT NULL CHECK (capacity_units > 0)
);

CREATE TABLE products (
    product_id  INTEGER PRIMARY KEY,
    sku         TEXT NOT NULL UNIQUE,
    product_name TEXT NOT NULL,
    category    TEXT NOT NULL CHECK (category IN
        ('Electronics', 'Home', 'Office', 'Fitness', 'Kitchen')),
    supplier_id INTEGER NOT NULL REFERENCES suppliers (supplier_id),
    unit_cost   REAL NOT NULL CHECK (unit_cost > 0),
    unit_price  REAL NOT NULL CHECK (unit_price > 0)
);

CREATE TABLE inventory (
    product_id        INTEGER NOT NULL REFERENCES products (product_id),
    warehouse_id      INTEGER NOT NULL REFERENCES warehouses (warehouse_id),
    quantity_on_hand  INTEGER NOT NULL CHECK (quantity_on_hand >= 0),
    reorder_point     INTEGER NOT NULL CHECK (reorder_point >= 0),
    last_counted_date TEXT NOT NULL,
    PRIMARY KEY (product_id, warehouse_id)
);

CREATE TABLE stock_movements (
    movement_id     INTEGER PRIMARY KEY,
    product_id      INTEGER NOT NULL REFERENCES products (product_id),
    warehouse_id    INTEGER NOT NULL REFERENCES warehouses (warehouse_id),
    movement_date   TEXT NOT NULL,  -- ISO date YYYY-MM-DD
    movement_type   TEXT NOT NULL CHECK (movement_type IN
        ('Sale', 'Restock', 'Return', 'Adjustment')),
    quantity_change INTEGER NOT NULL CHECK (quantity_change <> 0)
);

CREATE TABLE purchase_orders (
    po_id          INTEGER PRIMARY KEY,
    supplier_id    INTEGER NOT NULL REFERENCES suppliers (supplier_id),
    product_id     INTEGER NOT NULL REFERENCES products (product_id),
    warehouse_id   INTEGER NOT NULL REFERENCES warehouses (warehouse_id),
    order_date     TEXT NOT NULL,
    expected_date  TEXT NOT NULL,   -- order_date + promised lead time
    received_date  TEXT,            -- NULL while still in transit
    quantity_ordered  INTEGER NOT NULL CHECK (quantity_ordered > 0),
    quantity_received INTEGER CHECK (quantity_received >= 0)
);

CREATE INDEX idx_movements_product_date ON stock_movements (product_id, movement_date);
CREATE INDEX idx_movements_type_date    ON stock_movements (movement_type, movement_date);
CREATE INDEX idx_inventory_warehouse    ON inventory (warehouse_id);
CREATE INDEX idx_po_supplier            ON purchase_orders (supplier_id);
