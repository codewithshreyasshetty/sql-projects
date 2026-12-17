-- Analysis queries. Each query answers one business question.
-- Run sql/01_schema.sql, sql/02_seed_data.sql and sql/04_reporting_views.sql first.
-- Cohort = signup month, period index = months since signup month (0-based).
-- Only Completed orders count as purchases or revenue.

-- Q1. Cohort retention matrix: what share of each monthly cohort is still
--     buying 1, 3, 6 and 12 months after signup?  (cohort analysis, pivoting
--     with conditional aggregation)
SELECT
    cohort_month,
    cohort_size,
    MAX(CASE WHEN period_index = 0  THEN retention_pct END) AS month_0_pct,
    MAX(CASE WHEN period_index = 1  THEN retention_pct END) AS month_1_pct,
    MAX(CASE WHEN period_index = 3  THEN retention_pct END) AS month_3_pct,
    MAX(CASE WHEN period_index = 6  THEN retention_pct END) AS month_6_pct,
    MAX(CASE WHEN period_index = 12 THEN retention_pct END) AS month_12_pct
FROM vw_cohort_retention
GROUP BY cohort_month, cohort_size
ORDER BY cohort_month;

-- Q2. Which acquisition channels retain best? Retention at months 1, 3, 6
--     and 12, pooled across cohorts with censoring handled in the view.
SELECT
    acquisition_channel,
    MAX(CASE WHEN period_index = 1  THEN retention_pct END) AS month_1_pct,
    MAX(CASE WHEN period_index = 3  THEN retention_pct END) AS month_3_pct,
    MAX(CASE WHEN period_index = 6  THEN retention_pct END) AS month_6_pct,
    MAX(CASE WHEN period_index = 12 THEN retention_pct END) AS month_12_pct
FROM vw_channel_retention
GROUP BY acquisition_channel
ORDER BY month_6_pct DESC;

-- Q3. Lifetime value by cohort: revenue per signed-up customer so far, and
--     per customer who ever bought. Later cohorts have had less time, so
--     read this alongside Q1 rather than as a pure quality ranking.
SELECT
    cohort_month,
    COUNT(*) AS customers,
    SUM(CASE WHEN completed_orders > 0 THEN 1 ELSE 0 END) AS buyers,
    ROUND(100.0 * SUM(CASE WHEN completed_orders > 0 THEN 1 ELSE 0 END) / COUNT(*), 1)
        AS ever_bought_pct,
    ROUND(SUM(lifetime_revenue), 2) AS cohort_revenue,
    ROUND(AVG(lifetime_revenue), 2) AS ltv_per_signup,
    ROUND(SUM(lifetime_revenue) / NULLIF(SUM(CASE WHEN completed_orders > 0 THEN 1 ELSE 0 END), 0), 2)
        AS ltv_per_buyer,
    ROUND(AVG(completed_orders), 2) AS avg_orders_per_signup
FROM vw_customer_ltv
GROUP BY cohort_month
ORDER BY cohort_month;

-- Q4. Fixed-window LTV: revenue per signup in the first 6 months only, so
--     every cohort old enough is compared over the same window.
--     (CTE + conditional aggregation)
WITH windowed AS (
    SELECT cohort_month, cohort_size, SUM(revenue) AS revenue_first_6m
    FROM vw_cohort_retention
    WHERE period_index BETWEEN 0 AND 5
    GROUP BY cohort_month, cohort_size
)
SELECT
    cohort_month,
    cohort_size,
    ROUND(revenue_first_6m, 2) AS revenue_first_6m,
    ROUND(revenue_first_6m / cohort_size, 2) AS ltv_6m_per_signup
FROM windowed
WHERE cohort_month <= '2025-12'
ORDER BY cohort_month;

-- Q5. Repeat purchase rate by channel: of customers who bought once, how
--     many came back for a second order?  (segmentation)
SELECT
    acquisition_channel,
    COUNT(*) AS signups,
    SUM(CASE WHEN completed_orders >= 1 THEN 1 ELSE 0 END) AS buyers,
    SUM(CASE WHEN completed_orders >= 2 THEN 1 ELSE 0 END) AS repeat_buyers,
    ROUND(100.0 * SUM(CASE WHEN completed_orders >= 2 THEN 1 ELSE 0 END)
          / NULLIF(SUM(CASE WHEN completed_orders >= 1 THEN 1 ELSE 0 END), 0), 1)
        AS repeat_purchase_rate_pct,
    ROUND(AVG(lifetime_revenue), 2) AS ltv_per_signup
FROM vw_customer_ltv
GROUP BY acquisition_channel
ORDER BY repeat_purchase_rate_pct DESC;

-- Q6. Churn risk: segment buyers by days since their last order as of the
--     latest order date in the data. Who is drifting away, and how much
--     historical revenue sits in each risk band?  (CASE segmentation)
WITH as_of AS (SELECT MAX(order_date) AS d FROM vw_completed_orders),
segmented AS (
    SELECT
        l.*,
        CAST(julianday((SELECT d FROM as_of)) - julianday(l.last_order_date) AS INTEGER)
            AS days_since_last_order,
        CASE
            WHEN l.completed_orders = 0 THEN 'Never bought'
            WHEN julianday((SELECT d FROM as_of)) - julianday(l.last_order_date) <= 60
                THEN 'Active (<=60d)'
            WHEN julianday((SELECT d FROM as_of)) - julianday(l.last_order_date) <= 120
                THEN 'Cooling (61-120d)'
            WHEN julianday((SELECT d FROM as_of)) - julianday(l.last_order_date) <= 240
                THEN 'At risk (121-240d)'
            ELSE 'Dormant (>240d)'
        END AS risk_segment
    FROM vw_customer_ltv l
)
SELECT
    risk_segment,
    COUNT(*) AS customers,
    ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 1) AS customer_share_pct,
    ROUND(SUM(lifetime_revenue), 2) AS historical_revenue,
    ROUND(AVG(lifetime_revenue), 2) AS avg_ltv,
    ROUND(AVG(days_since_last_order)) AS avg_days_since_last_order
FROM segmented
GROUP BY risk_segment
ORDER BY avg_days_since_last_order;

-- Q7. New vs returning revenue by month: is growth coming from acquisition
--     or from the existing base? Includes month-over-month growth (LAG).
SELECT
    order_month,
    active_customers,
    new_customer_revenue,
    returning_customer_revenue,
    total_revenue,
    ROUND(100.0 * returning_customer_revenue / total_revenue, 1) AS returning_share_pct,
    ROUND(100.0 * (total_revenue - LAG(total_revenue) OVER (ORDER BY order_month))
          / LAG(total_revenue) OVER (ORDER BY order_month), 1) AS mom_growth_pct
FROM vw_monthly_new_returning
ORDER BY order_month;

-- Q8. How quickly do customers place a second order, by channel?
--     (self-join via window functions to find each customer's first two orders)
WITH ranked AS (
    SELECT
        customer_id,
        acquisition_channel,
        order_date,
        ROW_NUMBER() OVER (PARTITION BY customer_id ORDER BY order_date, order_id) AS seq
    FROM vw_completed_orders
),
pairs AS (
    SELECT
        f.acquisition_channel,
        julianday(s.order_date) - julianday(f.order_date) AS days_to_second
    FROM ranked f
    JOIN ranked s ON s.customer_id = f.customer_id AND s.seq = 2
    WHERE f.seq = 1
)
SELECT
    acquisition_channel,
    COUNT(*) AS repeat_buyers,
    ROUND(AVG(days_to_second), 1) AS avg_days_to_second_order,
    ROUND(100.0 * SUM(CASE WHEN days_to_second <= 30 THEN 1 ELSE 0 END) / COUNT(*), 1)
        AS pct_second_within_30d
FROM pairs
GROUP BY acquisition_channel
ORDER BY avg_days_to_second_order;

-- Q9. Revenue concentration: how much revenue do the top customer deciles
--     account for?  (NTILE window function)
WITH deciles AS (
    SELECT
        lifetime_revenue,
        NTILE(10) OVER (ORDER BY lifetime_revenue DESC) AS decile
    FROM vw_customer_ltv
    WHERE completed_orders > 0
)
SELECT
    decile,
    COUNT(*) AS customers,
    ROUND(SUM(lifetime_revenue), 2) AS revenue,
    ROUND(100.0 * SUM(lifetime_revenue) / SUM(SUM(lifetime_revenue)) OVER (), 1)
        AS revenue_share_pct,
    ROUND(100.0 * SUM(SUM(lifetime_revenue)) OVER (ORDER BY decile)
          / SUM(SUM(lifetime_revenue)) OVER (), 1) AS cumulative_share_pct
FROM deciles
GROUP BY decile
ORDER BY decile;

-- Q10. Cohort quality over time: is each new cohort bigger and does it
--      activate (buy in month 0) at a better rate than the last?
--      (LAG over cohort aggregates)
WITH cohort_stats AS (
    SELECT
        cohort_month,
        cohort_size,
        MAX(CASE WHEN period_index = 0 THEN retention_pct END) AS month_0_pct,
        MAX(CASE WHEN period_index = 1 THEN retention_pct END) AS month_1_pct
    FROM vw_cohort_retention
    GROUP BY cohort_month, cohort_size
)
SELECT
    cohort_month,
    cohort_size,
    cohort_size - LAG(cohort_size) OVER (ORDER BY cohort_month) AS size_change_vs_prev,
    month_0_pct AS activation_pct,
    month_1_pct,
    ROUND(month_1_pct - LAG(month_1_pct) OVER (ORDER BY cohort_month), 1)
        AS month_1_change_pp
FROM cohort_stats
ORDER BY cohort_month;
