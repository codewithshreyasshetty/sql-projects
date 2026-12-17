-- Analysis queries. Each query answers one business question.
-- Run sql/01_schema.sql, sql/02_seed_data.sql and sql/04_reporting_views.sql first.
-- Snapshot date is 2026-06-30. Demand window is Jan-Jun 2026 (181 days).

-- Q1. ABC classification: how concentrated is sales revenue, and how much
--     stock value sits in each class? A-items deserve tight control,
--     C-items should not tie up working capital.  (cumulative window share)
SELECT
    abc_class,
    COUNT(*) AS products,
    ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 1) AS product_share_pct,
    SUM(units_sold) AS units_sold,
    ROUND(SUM(sales_revenue), 2) AS sales_revenue,
    ROUND(100.0 * SUM(sales_revenue) / SUM(SUM(sales_revenue)) OVER (), 1)
        AS revenue_share_pct,
    SUM(units_on_hand) AS units_on_hand,
    ROUND(SUM(stock_value_at_cost), 2) AS stock_value_at_cost
FROM vw_product_inventory
GROUP BY abc_class
ORDER BY abc_class;

-- Q2. Stockout risk bands by days of cover: which products run out within
--     two weeks at the current sales rate?  (CASE segmentation)
WITH banded AS (
    SELECT
        *,
        CASE
            WHEN avg_daily_demand = 0 THEN 'No demand (dead)'
            WHEN days_of_cover < 7 THEN 'Critical (<7d cover)'
            WHEN days_of_cover < 14 THEN 'At risk (7-14d)'
            WHEN days_of_cover < 45 THEN 'Healthy (14-45d)'
            WHEN days_of_cover < 120 THEN 'Heavy (45-120d)'
            ELSE 'Overstocked (>120d)'
        END AS cover_band
    FROM vw_product_inventory
)
SELECT
    cover_band,
    COUNT(*) AS products,
    SUM(units_on_hand) AS units_on_hand,
    ROUND(SUM(stock_value_at_cost), 2) AS stock_value_at_cost,
    ROUND(AVG(days_of_cover), 1) AS avg_days_of_cover
FROM banded
GROUP BY cover_band
ORDER BY avg_days_of_cover;

-- Q3. Most urgent reorder alerts: lines at or below reorder point whose
--     cover is shorter than the supplier lead time will stock out before
--     a replenishment can arrive.  (joins via the alerts view)
SELECT
    sku,
    product_name,
    warehouse_name,
    supplier_name,
    promised_lead_days,
    quantity_on_hand,
    reorder_point,
    days_of_cover,
    suggested_order_qty
FROM vw_reorder_alerts
WHERE days_of_cover < promised_lead_days
ORDER BY days_of_cover ASC
LIMIT 20;

-- Q4. Dead and slow stock: products with almost no sales in 181 days but
--     cash still sitting on shelves. Candidates for markdown or clearance.
SELECT
    sku,
    product_name,
    category,
    abc_class,
    units_sold,
    last_sale_date,
    units_on_hand,
    stock_value_at_cost
FROM vw_product_inventory
WHERE units_sold <= 5 AND units_on_hand > 0
ORDER BY stock_value_at_cost DESC;

-- Q5. Warehouse utilisation: which sites are full, which have room, and
--     where are zero-stock lines concentrated?
SELECT *
FROM vw_warehouse_utilisation
ORDER BY utilisation_pct DESC;

-- Q6. Supplier lead-time reliability: promised vs actual, on-time rate and
--     fill rate. Long or unreliable lead times force higher safety stock.
SELECT *
FROM vw_supplier_performance
ORDER BY on_time_pct ASC;

-- Q7. Category view: inventory value vs sales velocity. A category holding
--     a large share of stock value but a small share of revenue is where
--     working capital is stuck.  (share-of-total window functions)
SELECT
    category,
    COUNT(*) AS products,
    SUM(units_sold) AS units_sold,
    ROUND(SUM(sales_revenue), 2) AS sales_revenue,
    ROUND(100.0 * SUM(sales_revenue) / SUM(SUM(sales_revenue)) OVER (), 1)
        AS revenue_share_pct,
    ROUND(SUM(stock_value_at_cost), 2) AS stock_value_at_cost,
    ROUND(100.0 * SUM(stock_value_at_cost) / SUM(SUM(stock_value_at_cost)) OVER (), 1)
        AS stock_value_share_pct,
    ROUND(AVG(days_of_cover), 1) AS avg_days_of_cover
FROM vw_product_inventory
GROUP BY category
ORDER BY sales_revenue DESC;

-- Q8. Monthly stock flow: units sold vs restocked, net change and
--     month-over-month sales change.  (time analysis + LAG)
WITH monthly AS (
    SELECT
        substr(movement_date, 1, 7) AS movement_month,
        SUM(CASE WHEN movement_type = 'Sale' THEN -quantity_change ELSE 0 END) AS units_sold,
        SUM(CASE WHEN movement_type = 'Restock' THEN quantity_change ELSE 0 END) AS units_restocked,
        SUM(CASE WHEN movement_type = 'Return' THEN quantity_change ELSE 0 END) AS units_returned,
        SUM(quantity_change) AS net_change
    FROM stock_movements
    GROUP BY movement_month
)
SELECT
    movement_month,
    units_sold,
    units_sold - LAG(units_sold) OVER (ORDER BY movement_month) AS sold_change_vs_prev,
    units_restocked,
    units_returned,
    net_change,
    SUM(net_change) OVER (ORDER BY movement_month) AS cumulative_net_change
FROM monthly
ORDER BY movement_month;

-- Q9. Top products by revenue, ranked inside their category, with cover so
--     best sellers at stockout risk stand out.  (RANK window function)
SELECT
    category,
    product_name,
    units_sold,
    sales_revenue,
    days_of_cover,
    abc_class,
    RANK() OVER (PARTITION BY category ORDER BY sales_revenue DESC) AS rank_in_category,
    RANK() OVER (ORDER BY sales_revenue DESC) AS overall_rank
FROM vw_product_inventory
ORDER BY overall_rank
LIMIT 15;

-- Q10. Overstock exposure: value locked in products with more than 120 days
--      of cover, and the excess above a 60-day cover target.
SELECT
    sku,
    product_name,
    category,
    abc_class,
    units_on_hand,
    days_of_cover,
    stock_value_at_cost,
    ROUND(MAX(0, units_on_hand - avg_daily_demand * 60) * unit_cost, 2)
        AS excess_value_above_60d_cover
FROM vw_product_inventory
WHERE days_of_cover > 120
ORDER BY excess_value_above_60d_cover DESC
LIMIT 20;
