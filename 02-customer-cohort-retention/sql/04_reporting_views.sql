-- Reporting views: cohort, retention and lifetime-value definitions in one place.
-- Cohort = signup month. Period index = whole months since the cohort month
-- (0 = signup month). Only Completed orders count as purchases or revenue.

DROP VIEW IF EXISTS vw_monthly_new_returning;
DROP VIEW IF EXISTS vw_channel_retention;
DROP VIEW IF EXISTS vw_customer_ltv;
DROP VIEW IF EXISTS vw_cohort_retention;
DROP VIEW IF EXISTS vw_completed_orders;

-- One row per completed order, tagged with the customer's cohort and the
-- period index in which the order falls.
CREATE VIEW vw_completed_orders AS
SELECT
    o.order_id,
    o.customer_id,
    c.acquisition_channel,
    c.region,
    substr(c.signup_date, 1, 7) AS cohort_month,
    o.order_date,
    substr(o.order_date, 1, 7) AS order_month,
    (CAST(substr(o.order_date, 1, 4) AS INTEGER) - CAST(substr(c.signup_date, 1, 4) AS INTEGER)) * 12
        + CAST(substr(o.order_date, 6, 2) AS INTEGER)
        - CAST(substr(c.signup_date, 6, 2) AS INTEGER) AS period_index,
    o.order_amount
FROM orders o
JOIN customers c ON c.customer_id = o.customer_id
WHERE o.status = 'Completed';

-- The cohort retention matrix in long form: for every cohort and period,
-- how many of the cohort's customers were active, and what they spent.
CREATE VIEW vw_cohort_retention AS
WITH cohorts AS (
    SELECT substr(signup_date, 1, 7) AS cohort_month, COUNT(*) AS cohort_size
    FROM customers
    GROUP BY cohort_month
)
SELECT
    co.cohort_month,
    co.cohort_size,
    a.period_index,
    COUNT(DISTINCT a.customer_id) AS active_customers,
    ROUND(100.0 * COUNT(DISTINCT a.customer_id) / co.cohort_size, 1) AS retention_pct,
    COUNT(*) AS orders,
    ROUND(SUM(a.order_amount), 2) AS revenue
FROM cohorts co
JOIN vw_completed_orders a ON a.cohort_month = co.cohort_month
GROUP BY co.cohort_month, co.cohort_size, a.period_index;

-- Lifetime value per customer (customers who never bought appear with zeros).
CREATE VIEW vw_customer_ltv AS
SELECT
    c.customer_id,
    c.customer_name,
    c.acquisition_channel,
    c.region,
    substr(c.signup_date, 1, 7) AS cohort_month,
    c.signup_date,
    COUNT(a.order_id) AS completed_orders,
    ROUND(COALESCE(SUM(a.order_amount), 0), 2) AS lifetime_revenue,
    MIN(a.order_date) AS first_order_date,
    MAX(a.order_date) AS last_order_date
FROM customers c
LEFT JOIN vw_completed_orders a ON a.customer_id = c.customer_id
GROUP BY c.customer_id, c.customer_name, c.acquisition_channel, c.region,
         cohort_month, c.signup_date;

-- Retention by acquisition channel and period index (all cohorts pooled).
-- Only periods a cohort could actually reach by the last order month are
-- counted in the denominator, so late cohorts do not drag down late periods.
CREATE VIEW vw_channel_retention AS
WITH bounds AS (
    SELECT MAX(order_month) AS last_month FROM vw_completed_orders
),
eligible AS (
    SELECT
        c.acquisition_channel,
        (CAST(substr(b.last_month, 1, 4) AS INTEGER) - CAST(substr(c.signup_date, 1, 4) AS INTEGER)) * 12
            + CAST(substr(b.last_month, 6, 2) AS INTEGER)
            - CAST(substr(c.signup_date, 6, 2) AS INTEGER) AS max_period
    FROM customers c CROSS JOIN bounds b
),
periods AS (
    SELECT DISTINCT period_index FROM vw_completed_orders
),
denominator AS (
    SELECT e.acquisition_channel, p.period_index, COUNT(*) AS eligible_customers
    FROM eligible e
    JOIN periods p ON p.period_index <= e.max_period
    GROUP BY e.acquisition_channel, p.period_index
)
SELECT
    d.acquisition_channel,
    d.period_index,
    d.eligible_customers,
    COUNT(DISTINCT a.customer_id) AS active_customers,
    ROUND(100.0 * COUNT(DISTINCT a.customer_id) / d.eligible_customers, 1) AS retention_pct
FROM denominator d
LEFT JOIN vw_completed_orders a
       ON a.acquisition_channel = d.acquisition_channel
      AND a.period_index = d.period_index
GROUP BY d.acquisition_channel, d.period_index, d.eligible_customers;

-- Monthly revenue split into first-ever orders (new) vs repeat orders.
CREATE VIEW vw_monthly_new_returning AS
WITH ranked AS (
    SELECT
        *,
        ROW_NUMBER() OVER (PARTITION BY customer_id
                           ORDER BY order_date, order_id) AS order_seq
    FROM vw_completed_orders
)
SELECT
    order_month,
    COUNT(DISTINCT customer_id) AS active_customers,
    COUNT(*) AS orders,
    ROUND(SUM(CASE WHEN order_seq = 1 THEN order_amount ELSE 0 END), 2) AS new_customer_revenue,
    ROUND(SUM(CASE WHEN order_seq > 1 THEN order_amount ELSE 0 END), 2) AS returning_customer_revenue,
    ROUND(SUM(order_amount), 2) AS total_revenue
FROM ranked
GROUP BY order_month;
