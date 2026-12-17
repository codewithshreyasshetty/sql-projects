-- 09 Logistics Delivery Performance: schema
-- One row per shipment. promised_date is the customer-facing delivery
-- promise; delivered_date is NULL only for shipments still in transit or
-- lost, which performance queries must exclude from on-time denominators.

DROP TABLE IF EXISTS shipments;
DROP TABLE IF EXISTS carriers;

CREATE TABLE carriers (
    carrier_id   INTEGER PRIMARY KEY,
    carrier_name TEXT NOT NULL,
    carrier_type TEXT NOT NULL CHECK (carrier_type IN ('National', 'Regional', 'Express'))
);

CREATE TABLE shipments (
    shipment_id    INTEGER PRIMARY KEY,
    carrier_id     INTEGER NOT NULL REFERENCES carriers (carrier_id),
    origin_city    TEXT NOT NULL,
    destination_city TEXT NOT NULL,
    lane           TEXT NOT NULL,  -- 'Origin -> Destination'
    service_level  TEXT NOT NULL CHECK (service_level IN ('Standard', 'Express', 'Economy')),
    ship_date      TEXT NOT NULL,  -- YYYY-MM-DD
    promised_date  TEXT NOT NULL,  -- YYYY-MM-DD
    delivered_date TEXT,           -- YYYY-MM-DD, NULL if not delivered
    status         TEXT NOT NULL CHECK (status IN ('Delivered', 'In Transit', 'Lost')),
    weight_kg      REAL NOT NULL CHECK (weight_kg > 0),
    shipping_cost  REAL NOT NULL CHECK (shipping_cost > 0),  -- USD
    damaged        INTEGER NOT NULL CHECK (damaged IN (0, 1)),
    exception_flag INTEGER NOT NULL CHECK (exception_flag IN (0, 1))
);

CREATE INDEX idx_ship_carrier ON shipments (carrier_id);
CREATE INDEX idx_ship_lane ON shipments (lane);
CREATE INDEX idx_ship_ship_date ON shipments (ship_date);
CREATE INDEX idx_ship_status ON shipments (status);
