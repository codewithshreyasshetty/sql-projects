-- Analysis queries. Each query answers one business question.
-- Run sql/01_schema.sql, sql/02_seed_data.sql and sql/04_reporting_views.sql first.

-- Q1. How is revenue trending month by month, and what is the
--     month-over-month growth rate?            (time-based analysis, LAG)
WITH monthly AS (
    SELECT * FROM vw_monthly_sales
)
SELECT
    order_month,
    orders,
    revenue,
    LAG(revenue) OVER (ORDER BY order_month) AS prev_month_revenue,
    ROUND(100.0 * (revenue - LAG(revenue) OVER (ORDER BY order_month))
          / LAG(revenue) OVER (ORDER BY order_month), 1) AS mom_growth_pct,
    avg_order_value
FROM monthly
ORDER BY order_month;

-- Q2. What is cumulative revenue over time?   (cumulative metrics)
SELECT
    order_month,
    revenue,
    ROUND(SUM(revenue) OVER (ORDER BY order_month), 2) AS cumulative_revenue,
    ROUND(SUM(profit)  OVER (ORDER BY order_month), 2) AS cumulative_profit
FROM vw_monthly_sales
ORDER BY order_month;

-- Q3. Which categories drive revenue, and which are most profitable?
--                                              (performance analysis)
SELECT *
FROM vw_category_performance
ORDER BY revenue DESC;

-- Q4. Top 10 products by revenue, ranked inside their category.
--                                              (window functions: RANK)
SELECT
    category,
    product_name,
    units_sold,
    revenue,
    profit_margin_pct,
    RANK() OVER (PARTITION BY category ORDER BY revenue DESC) AS rank_in_category,
    RANK() OVER (ORDER BY revenue DESC) AS overall_rank
FROM vw_product_performance
ORDER BY overall_rank
LIMIT 10;

-- Q5. Which products sell a lot but make little margin (or the reverse)?
SELECT
    product_name,
    category,
    units_sold,
    revenue,
    profit,
    profit_margin_pct
FROM vw_product_performance
ORDER BY profit_margin_pct ASC
LIMIT 10;

-- Q6. How do customer segments compare?       (segmentation)
SELECT
    segment,
    COUNT(*) AS customers,
    SUM(completed_orders) AS completed_orders,
    ROUND(SUM(lifetime_revenue), 2) AS revenue,
    ROUND(AVG(lifetime_revenue), 2) AS avg_revenue_per_customer,
    ROUND(100.0 * SUM(lifetime_revenue) / SUM(SUM(lifetime_revenue)) OVER (), 1)
        AS revenue_share_pct
FROM vw_customer_summary
GROUP BY segment
ORDER BY revenue DESC;

-- Q7. RFM-style customer segmentation: recency, frequency, monetary value.
--     Customers are scored into quartiles with NTILE.   (CTEs + NTILE)
WITH scored AS (
    SELECT
        customer_id,
        customer_name,
        segment,
        region,
        completed_orders,
        lifetime_revenue,
        CAST(julianday((SELECT MAX(order_date) FROM orders))
             - julianday(last_order_date) AS INTEGER) AS days_since_last_order,
        NTILE(4) OVER (ORDER BY lifetime_revenue DESC) AS monetary_quartile,
        NTILE(4) OVER (ORDER BY completed_orders DESC) AS frequency_quartile
    FROM vw_customer_summary
    WHERE completed_orders > 0
)
SELECT
    CASE
        WHEN monetary_quartile = 1 AND frequency_quartile = 1 THEN 'Champions'
        WHEN monetary_quartile = 1 THEN 'Big spenders'
        WHEN frequency_quartile = 1 THEN 'Loyal regulars'
        WHEN days_since_last_order > 270 THEN 'At risk / dormant'
        ELSE 'Regular'
    END AS customer_segment,
    COUNT(*) AS customers,
    ROUND(AVG(lifetime_revenue), 2) AS avg_lifetime_revenue,
    ROUND(AVG(completed_orders), 1) AS avg_orders,
    ROUND(AVG(days_since_last_order)) AS avg_days_since_last_order
FROM scored
GROUP BY customer_segment
ORDER BY avg_lifetime_revenue DESC;

-- Q8. Which regions and channels perform best?   (joins + grouping)
SELECT
    region,
    channel,
    COUNT(DISTINCT order_id) AS orders,
    ROUND(SUM(line_revenue), 2) AS revenue,
    ROUND(SUM(line_revenue) / COUNT(DISTINCT order_id), 2) AS avg_order_value
FROM vw_order_revenue
GROUP BY region, channel
ORDER BY revenue DESC;

-- Q9. Repeat-purchase behaviour: how many customers buy once vs. come back?
WITH per_customer AS (
    SELECT customer_id, COUNT(DISTINCT order_id) AS orders
    FROM vw_order_revenue
    GROUP BY customer_id
)
SELECT
    CASE WHEN orders = 1 THEN '1 order'
         WHEN orders BETWEEN 2 AND 3 THEN '2-3 orders'
         WHEN orders BETWEEN 4 AND 6 THEN '4-6 orders'
         ELSE '7+ orders' END AS purchase_band,
    COUNT(*) AS customers,
    ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 1) AS pct_of_buyers
FROM per_customer
GROUP BY purchase_band
ORDER BY MIN(orders);

-- Q10. Order quality: what share of orders are cancelled or returned,
--      and does it vary by channel?   (data-quality / operations check)
SELECT
    channel,
    COUNT(*) AS total_orders,
    SUM(status = 'Completed') AS completed,
    SUM(status = 'Cancelled') AS cancelled,
    SUM(status = 'Returned')  AS returned,
    ROUND(100.0 * SUM(status != 'Completed') / COUNT(*), 1) AS problem_rate_pct
FROM orders
GROUP BY channel
ORDER BY problem_rate_pct DESC;
