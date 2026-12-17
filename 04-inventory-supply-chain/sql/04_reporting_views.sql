-- Reporting views: demand, cover, ABC class and supplier definitions in one place.
-- Demand window = the stock_movements date range (Jan-Jun 2026, 181 days).
-- Days of cover = units on hand / average daily units sold.

DROP VIEW IF EXISTS vw_supplier_performance;
DROP VIEW IF EXISTS vw_reorder_alerts;
DROP VIEW IF EXISTS vw_warehouse_utilisation;
DROP VIEW IF EXISTS vw_product_inventory;
DROP VIEW IF EXISTS vw_product_demand;

-- Sales velocity per product over the movement window.
CREATE VIEW vw_product_demand AS
WITH window_days AS (
    SELECT julianday(MAX(movement_date)) - julianday(MIN(movement_date)) + 1 AS days
    FROM stock_movements
)
SELECT
    p.product_id,
    p.sku,
    p.product_name,
    p.category,
    COALESCE(SUM(CASE WHEN m.movement_type = 'Sale' THEN -m.quantity_change END), 0)
        AS units_sold,
    COALESCE(SUM(CASE WHEN m.movement_type = 'Return' THEN m.quantity_change END), 0)
        AS units_returned,
    ROUND(COALESCE(SUM(CASE WHEN m.movement_type = 'Sale'
                            THEN -m.quantity_change * p.unit_price END), 0), 2)
        AS sales_revenue,
    ROUND(COALESCE(SUM(CASE WHEN m.movement_type = 'Sale' THEN -m.quantity_change END), 0)
          * 1.0 / (SELECT days FROM window_days), 3) AS avg_daily_demand,
    MAX(CASE WHEN m.movement_type = 'Sale' THEN m.movement_date END) AS last_sale_date
FROM products p
LEFT JOIN stock_movements m ON m.product_id = p.product_id
GROUP BY p.product_id, p.sku, p.product_name, p.category;

-- Product-level stock position with days of cover and ABC classification.
-- ABC by cumulative share of sales revenue: A = first 70%, B = next 20%, C = rest.
CREATE VIEW vw_product_inventory AS
WITH stock AS (
    SELECT product_id, SUM(quantity_on_hand) AS units_on_hand,
           SUM(reorder_point) AS total_reorder_point
    FROM inventory
    GROUP BY product_id
),
joined AS (
    SELECT
        d.product_id, d.sku, d.product_name, d.category,
        p.supplier_id, p.unit_cost, p.unit_price,
        s.units_on_hand, s.total_reorder_point,
        ROUND(s.units_on_hand * p.unit_cost, 2) AS stock_value_at_cost,
        d.units_sold, d.sales_revenue, d.avg_daily_demand, d.last_sale_date,
        CASE WHEN d.avg_daily_demand > 0
             THEN ROUND(s.units_on_hand / d.avg_daily_demand, 1) END AS days_of_cover
    FROM vw_product_demand d
    JOIN products p ON p.product_id = d.product_id
    JOIN stock s ON s.product_id = d.product_id
),
ranked AS (
    SELECT
        *,
        SUM(sales_revenue) OVER (ORDER BY sales_revenue DESC, product_id)
            / NULLIF(SUM(sales_revenue) OVER (), 0) AS cumulative_revenue_share
    FROM joined
)
SELECT
    *,
    CASE
        WHEN cumulative_revenue_share <= 0.70 THEN 'A'
        WHEN cumulative_revenue_share <= 0.90 THEN 'B'
        ELSE 'C'
    END AS abc_class
FROM ranked;

-- Stock held vs capacity per warehouse.
CREATE VIEW vw_warehouse_utilisation AS
SELECT
    w.warehouse_id,
    w.warehouse_name,
    w.city,
    w.capacity_units,
    SUM(i.quantity_on_hand) AS units_on_hand,
    ROUND(100.0 * SUM(i.quantity_on_hand) / w.capacity_units, 1) AS utilisation_pct,
    w.capacity_units - SUM(i.quantity_on_hand) AS free_units,
    COUNT(DISTINCT i.product_id) AS product_lines,
    SUM(CASE WHEN i.quantity_on_hand = 0 THEN 1 ELSE 0 END) AS zero_stock_lines,
    ROUND(SUM(i.quantity_on_hand * p.unit_cost), 2) AS stock_value_at_cost
FROM warehouses w
JOIN inventory i ON i.warehouse_id = w.warehouse_id
JOIN products p ON p.product_id = i.product_id
GROUP BY w.warehouse_id, w.warehouse_name, w.city, w.capacity_units;

-- Lines at or below reorder point, with cover at that warehouse's own
-- sales rate and a suggested order quantity (cover lead time + 30 days).
CREATE VIEW vw_reorder_alerts AS
WITH wh_demand AS (
    SELECT
        m.product_id,
        m.warehouse_id,
        SUM(CASE WHEN m.movement_type = 'Sale' THEN -m.quantity_change ELSE 0 END) * 1.0
            / (SELECT julianday(MAX(movement_date)) - julianday(MIN(movement_date)) + 1
               FROM stock_movements) AS avg_daily_demand
    FROM stock_movements m
    GROUP BY m.product_id, m.warehouse_id
)
SELECT
    i.product_id,
    p.sku,
    p.product_name,
    p.category,
    w.warehouse_name,
    s.supplier_name,
    s.promised_lead_days,
    i.quantity_on_hand,
    i.reorder_point,
    ROUND(COALESCE(d.avg_daily_demand, 0), 3) AS avg_daily_demand,
    CASE WHEN COALESCE(d.avg_daily_demand, 0) > 0
         THEN ROUND(i.quantity_on_hand / d.avg_daily_demand, 1) END AS days_of_cover,
    MAX(0, CAST(ROUND(COALESCE(d.avg_daily_demand, 0) * (s.promised_lead_days + 30))
                AS INTEGER) - i.quantity_on_hand) AS suggested_order_qty
FROM inventory i
JOIN products p ON p.product_id = i.product_id
JOIN warehouses w ON w.warehouse_id = i.warehouse_id
JOIN suppliers s ON s.supplier_id = p.supplier_id
LEFT JOIN wh_demand d ON d.product_id = i.product_id AND d.warehouse_id = i.warehouse_id
WHERE i.quantity_on_hand <= i.reorder_point
  AND COALESCE(d.avg_daily_demand, 0) > 0;

-- Supplier delivery performance from received purchase orders.
CREATE VIEW vw_supplier_performance AS
SELECT
    s.supplier_id,
    s.supplier_name,
    s.country,
    s.promised_lead_days,
    COUNT(po.po_id) AS purchase_orders,
    SUM(CASE WHEN po.received_date IS NOT NULL THEN 1 ELSE 0 END) AS received_orders,
    SUM(CASE WHEN po.received_date IS NULL THEN 1 ELSE 0 END) AS in_transit_orders,
    ROUND(AVG(CASE WHEN po.received_date IS NOT NULL
                   THEN julianday(po.received_date) - julianday(po.order_date) END), 1)
        AS avg_actual_lead_days,
    ROUND(AVG(CASE WHEN po.received_date IS NOT NULL
                   THEN julianday(po.received_date) - julianday(po.expected_date) END), 1)
        AS avg_days_late,
    ROUND(100.0 * SUM(CASE WHEN po.received_date IS NOT NULL
                            AND po.received_date <= po.expected_date THEN 1 ELSE 0 END)
          / NULLIF(SUM(CASE WHEN po.received_date IS NOT NULL THEN 1 ELSE 0 END), 0), 1)
        AS on_time_pct,
    ROUND(100.0 * SUM(po.quantity_received) / NULLIF(SUM(
              CASE WHEN po.received_date IS NOT NULL THEN po.quantity_ordered END), 0), 1)
        AS fill_rate_pct
FROM suppliers s
LEFT JOIN purchase_orders po ON po.supplier_id = s.supplier_id
GROUP BY s.supplier_id, s.supplier_name, s.country, s.promised_lead_days;
