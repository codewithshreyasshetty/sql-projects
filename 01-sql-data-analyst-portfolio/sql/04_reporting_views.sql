-- Reusable reporting views.
-- Business rule used everywhere below: only Completed orders count as revenue.
-- Cancelled and Returned orders are analysed separately (see query 10).

DROP VIEW IF EXISTS vw_category_performance;
DROP VIEW IF EXISTS vw_product_performance;
DROP VIEW IF EXISTS vw_customer_summary;
DROP VIEW IF EXISTS vw_monthly_sales;
DROP VIEW IF EXISTS vw_order_revenue;

-- One row per completed order line, with revenue and profit worked out once.
CREATE VIEW vw_order_revenue AS
SELECT
    o.order_id,
    o.order_date,
    strftime('%Y-%m', o.order_date) AS order_month,
    o.channel,
    c.customer_id,
    c.segment,
    c.region,
    p.product_id,
    p.product_name,
    p.category,
    oi.quantity,
    oi.discount_pct,
    ROUND(oi.quantity * p.unit_price * (1 - oi.discount_pct), 2) AS line_revenue,
    ROUND(oi.quantity * (p.unit_price * (1 - oi.discount_pct) - p.unit_cost), 2) AS line_profit
FROM orders o
JOIN customers   c  ON c.customer_id = o.customer_id
JOIN order_items oi ON oi.order_id   = o.order_id
JOIN products    p  ON p.product_id  = oi.product_id
WHERE o.status = 'Completed';

CREATE VIEW vw_monthly_sales AS
SELECT
    order_month,
    COUNT(DISTINCT order_id)    AS orders,
    COUNT(DISTINCT customer_id) AS active_customers,
    SUM(quantity)               AS units_sold,
    ROUND(SUM(line_revenue), 2) AS revenue,
    ROUND(SUM(line_profit), 2)  AS profit,
    ROUND(SUM(line_revenue) / COUNT(DISTINCT order_id), 2) AS avg_order_value
FROM vw_order_revenue
GROUP BY order_month;

CREATE VIEW vw_customer_summary AS
SELECT
    c.customer_id,
    c.customer_name,
    c.segment,
    c.region,
    c.signup_date,
    COUNT(DISTINCT r.order_id)  AS completed_orders,
    ROUND(COALESCE(SUM(r.line_revenue), 0), 2) AS lifetime_revenue,
    ROUND(COALESCE(SUM(r.line_profit), 0), 2)  AS lifetime_profit,
    MIN(r.order_date) AS first_order_date,
    MAX(r.order_date) AS last_order_date
FROM customers c
LEFT JOIN vw_order_revenue r ON r.customer_id = c.customer_id
GROUP BY c.customer_id, c.customer_name, c.segment, c.region, c.signup_date;

CREATE VIEW vw_product_performance AS
SELECT
    p.product_id,
    p.product_name,
    p.category,
    COALESCE(SUM(r.quantity), 0) AS units_sold,
    ROUND(COALESCE(SUM(r.line_revenue), 0), 2) AS revenue,
    ROUND(COALESCE(SUM(r.line_profit), 0), 2)  AS profit,
    CASE WHEN COALESCE(SUM(r.line_revenue), 0) = 0 THEN NULL
         ELSE ROUND(100.0 * SUM(r.line_profit) / SUM(r.line_revenue), 1)
    END AS profit_margin_pct
FROM products p
LEFT JOIN vw_order_revenue r ON r.product_id = p.product_id
GROUP BY p.product_id, p.product_name, p.category;

CREATE VIEW vw_category_performance AS
SELECT
    category,
    COUNT(DISTINCT order_id)    AS orders,
    SUM(quantity)               AS units_sold,
    ROUND(SUM(line_revenue), 2) AS revenue,
    ROUND(SUM(line_profit), 2)  AS profit,
    ROUND(100.0 * SUM(line_profit) / SUM(line_revenue), 1) AS profit_margin_pct,
    ROUND(100.0 * SUM(line_revenue) / SUM(SUM(line_revenue)) OVER (), 1) AS revenue_share_pct
FROM vw_order_revenue
GROUP BY category;
