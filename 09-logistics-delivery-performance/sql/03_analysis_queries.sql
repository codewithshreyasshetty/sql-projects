-- 09 Logistics Delivery Performance: analysis queries
-- Each numbered query answers one business question. Run after
-- 01_schema.sql, 02_seed_data.sql and 04_reporting_views.sql.
-- On-time rates always use delivered shipments as the denominator.

-- Q1. Which carrier is most reliable, and what do we pay for it?
-- On-time percentage next to cost per kg exposes the price of reliability.
SELECT carrier_name, carrier_type, shipments, delivered, on_time_pct,
       avg_transit_days, cost_per_kg, damage_rate_pct, exception_rate_pct
FROM vw_carrier_scorecard
ORDER BY on_time_pct DESC;

-- Q2. Monthly trend: is delivery performance improving, and what happens
-- in the November to December peak?
SELECT ship_month, shipments, delivered, on_time_pct, avg_transit_days,
       cost_per_kg, damage_rate_pct, exception_rate_pct
FROM vw_monthly_delivery_trend
ORDER BY ship_month;

-- Q3. When shipments are late, how late are they? Distribution of late
-- days with each bucket's share of delivered shipments.
WITH buckets AS (
    SELECT
        CASE
            WHEN late_days <= 0 THEN 'On time or early'
            WHEN late_days = 1 THEN '1 day late'
            WHEN late_days = 2 THEN '2 days late'
            WHEN late_days = 3 THEN '3 days late'
            WHEN late_days BETWEEN 4 AND 5 THEN '4-5 days late'
            ELSE '6+ days late'
        END AS late_bucket,
        CASE
            WHEN late_days <= 0 THEN 0
            WHEN late_days = 1 THEN 1
            WHEN late_days = 2 THEN 2
            WHEN late_days = 3 THEN 3
            WHEN late_days BETWEEN 4 AND 5 THEN 4
            ELSE 5
        END AS bucket_order
    FROM vw_shipment_performance
    WHERE status = 'Delivered'
)
SELECT
    late_bucket,
    COUNT(*) AS shipments,
    ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 1) AS share_pct,
    ROUND(100.0 * SUM(COUNT(*)) OVER (ORDER BY bucket_order)
          / SUM(COUNT(*)) OVER (), 1) AS cumulative_share_pct
FROM buckets
GROUP BY late_bucket, bucket_order
ORDER BY bucket_order;

-- Q4. Cost per kg by lane: which lanes are expensive for their distance,
-- and does the cheapest lane also deliver on time?
SELECT lane, shipments, on_time_pct, avg_transit_days, cost_per_kg,
       avg_weight_kg
FROM vw_lane_performance
ORDER BY cost_per_kg DESC;

-- Q5. Worst lanes by on-time performance (minimum 100 shipments so small
-- samples do not dominate), ranked with RANK.
SELECT
    RANK() OVER (ORDER BY on_time_pct ASC) AS worst_rank,
    lane, shipments, on_time_pct, avg_transit_days, cost_per_kg,
    damage_rate_pct
FROM vw_lane_performance
WHERE shipments >= 100
ORDER BY on_time_pct ASC
LIMIT 10;

-- Q6. Damage and exception rates by carrier: who handles freight most
-- carefully, and how often does something go wrong in transit?
SELECT
    carrier_name,
    COUNT(*) AS shipments,
    SUM(damaged) AS damaged_shipments,
    ROUND(100.0 * SUM(damaged) / SUM(status = 'Delivered'), 2)
        AS damage_rate_pct,
    SUM(exception_flag) AS exception_shipments,
    ROUND(100.0 * AVG(exception_flag), 2) AS exception_rate_pct,
    ROUND(100.0 * AVG(CASE WHEN exception_flag = 1 THEN on_time END), 1)
        AS on_time_pct_with_exception,
    ROUND(100.0 * AVG(CASE WHEN exception_flag = 0 THEN on_time END), 1)
        AS on_time_pct_without_exception
FROM vw_shipment_performance
GROUP BY carrier_name
ORDER BY damage_rate_pct DESC;

-- Q7. Transit-time percentiles by carrier (p50 and p90). SQLite has no
-- percentile function, so ROW_NUMBER over each carrier picks the shipment
-- at the 50th and 90th percentile position. The p90 is what a customer
-- promise should be set against, not the average.
WITH ranked AS (
    SELECT
        carrier_name,
        transit_days,
        ROW_NUMBER() OVER (PARTITION BY carrier_name
                           ORDER BY transit_days) AS rn,
        COUNT(*) OVER (PARTITION BY carrier_name) AS n
    FROM vw_shipment_performance
    WHERE status = 'Delivered'
)
SELECT
    carrier_name,
    MAX(n) AS delivered,
    MAX(CASE WHEN rn = CAST(0.50 * n + 0.5 AS INTEGER)
             THEN transit_days END) AS p50_transit_days,
    MAX(CASE WHEN rn = CAST(0.90 * n + 0.5 AS INTEGER)
             THEN transit_days END) AS p90_transit_days,
    MAX(transit_days) AS max_transit_days
FROM ranked
GROUP BY carrier_name
ORDER BY p90_transit_days, p50_transit_days;

-- Q8. Is Express worth it? Performance and cost by service level.
SELECT
    service_level,
    COUNT(*) AS shipments,
    ROUND(100.0 * AVG(on_time), 1) AS on_time_pct,
    ROUND(AVG(transit_days), 2) AS avg_transit_days,
    ROUND(SUM(shipping_cost) / SUM(weight_kg), 2) AS cost_per_kg,
    ROUND(AVG(shipping_cost), 2) AS avg_cost_per_shipment
FROM vw_shipment_performance
GROUP BY service_level
ORDER BY avg_transit_days;

-- Q9. Carrier by lane: the best and worst combinations. A carrier that is
-- fine overall can still be the wrong choice on a specific lane.
-- (Combinations under 30 shipments are excluded as too noisy.)
WITH combos AS (
    SELECT
        carrier_name,
        lane,
        COUNT(*) AS shipments,
        ROUND(100.0 * AVG(on_time), 1) AS on_time_pct,
        ROUND(SUM(shipping_cost) / SUM(weight_kg), 2) AS cost_per_kg
    FROM vw_shipment_performance
    GROUP BY carrier_name, lane
    HAVING COUNT(*) >= 30
),
ranked AS (
    SELECT *,
           RANK() OVER (ORDER BY on_time_pct DESC) AS best_rank,
           RANK() OVER (ORDER BY on_time_pct ASC) AS worst_rank
    FROM combos
)
SELECT carrier_name, lane, shipments, on_time_pct, cost_per_kg,
       CASE WHEN best_rank <= 5 THEN 'Best 5' ELSE 'Worst 5' END AS group_label
FROM ranked
WHERE best_rank <= 5 OR worst_rank <= 5
ORDER BY on_time_pct DESC;

-- Q10. Monthly carrier ranking with a 3-month rolling on-time rate:
-- who is consistently top, and who is slipping?
WITH monthly AS (
    SELECT
        ship_month,
        carrier_name,
        COUNT(*) AS shipments,
        ROUND(100.0 * AVG(on_time), 1) AS on_time_pct
    FROM vw_shipment_performance
    GROUP BY ship_month, carrier_name
)
SELECT
    ship_month,
    carrier_name,
    shipments,
    on_time_pct,
    RANK() OVER (PARTITION BY ship_month ORDER BY on_time_pct DESC)
        AS monthly_rank,
    ROUND(AVG(on_time_pct) OVER (
        PARTITION BY carrier_name ORDER BY ship_month
        ROWS BETWEEN 2 PRECEDING AND CURRENT ROW), 1)
        AS rolling_3m_on_time_pct
FROM monthly
ORDER BY ship_month, monthly_rank;
