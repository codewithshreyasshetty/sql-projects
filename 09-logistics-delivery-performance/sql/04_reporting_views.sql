-- 09 Logistics Delivery Performance: reporting views
-- On-time, late days and transit time are defined once here. Only delivered
-- shipments have an on-time verdict; in-transit and lost shipments are
-- excluded from on-time denominators everywhere downstream.

DROP VIEW IF EXISTS vw_shipment_performance;
DROP VIEW IF EXISTS vw_carrier_scorecard;
DROP VIEW IF EXISTS vw_lane_performance;
DROP VIEW IF EXISTS vw_monthly_delivery_trend;

-- One row per shipment with derived delivery metrics.
CREATE VIEW vw_shipment_performance AS
SELECT
    s.shipment_id,
    c.carrier_name,
    c.carrier_type,
    s.lane,
    s.origin_city,
    s.destination_city,
    s.service_level,
    s.ship_date,
    strftime('%Y-%m', s.ship_date) AS ship_month,
    s.promised_date,
    s.delivered_date,
    s.status,
    s.weight_kg,
    s.shipping_cost,
    ROUND(s.shipping_cost / s.weight_kg, 2) AS cost_per_kg,
    s.damaged,
    s.exception_flag,
    CASE WHEN s.status = 'Delivered'
         THEN CAST(julianday(s.delivered_date) - julianday(s.ship_date)
                   AS INTEGER) END AS transit_days,
    CASE WHEN s.status = 'Delivered'
         THEN CAST(julianday(s.delivered_date) - julianday(s.promised_date)
                   AS INTEGER) END AS late_days,
    CASE WHEN s.status = 'Delivered'
         THEN CASE WHEN s.delivered_date <= s.promised_date THEN 1 ELSE 0 END
         END AS on_time
FROM shipments s
JOIN carriers c ON c.carrier_id = s.carrier_id;

-- Carrier scorecard: reliability, speed, cost and quality side by side.
CREATE VIEW vw_carrier_scorecard AS
SELECT
    carrier_name,
    carrier_type,
    COUNT(*) AS shipments,
    SUM(status = 'Delivered') AS delivered,
    SUM(status = 'In Transit') AS in_transit,
    SUM(status = 'Lost') AS lost,
    ROUND(100.0 * AVG(on_time), 1) AS on_time_pct,
    ROUND(AVG(transit_days), 2) AS avg_transit_days,
    ROUND(AVG(CASE WHEN late_days > 0 THEN late_days END), 2)
        AS avg_late_days_when_late,
    ROUND(SUM(shipping_cost), 2) AS total_cost,
    ROUND(SUM(shipping_cost) / SUM(weight_kg), 2) AS cost_per_kg,
    ROUND(100.0 * SUM(damaged) / SUM(status = 'Delivered'), 2)
        AS damage_rate_pct,
    ROUND(100.0 * AVG(exception_flag), 2) AS exception_rate_pct
FROM vw_shipment_performance
GROUP BY carrier_name, carrier_type;

-- Lane performance: where the network is slow, late or expensive.
CREATE VIEW vw_lane_performance AS
SELECT
    lane,
    COUNT(*) AS shipments,
    SUM(status = 'Delivered') AS delivered,
    ROUND(100.0 * AVG(on_time), 1) AS on_time_pct,
    ROUND(AVG(transit_days), 2) AS avg_transit_days,
    ROUND(SUM(shipping_cost), 2) AS total_cost,
    ROUND(SUM(shipping_cost) / SUM(weight_kg), 2) AS cost_per_kg,
    ROUND(AVG(weight_kg), 2) AS avg_weight_kg,
    ROUND(100.0 * SUM(damaged) / SUM(status = 'Delivered'), 2)
        AS damage_rate_pct
FROM vw_shipment_performance
GROUP BY lane;

-- Monthly trend by ship month: volume, on-time rate, speed and cost.
CREATE VIEW vw_monthly_delivery_trend AS
SELECT
    ship_month,
    COUNT(*) AS shipments,
    SUM(status = 'Delivered') AS delivered,
    ROUND(100.0 * AVG(on_time), 1) AS on_time_pct,
    ROUND(AVG(transit_days), 2) AS avg_transit_days,
    ROUND(SUM(shipping_cost), 2) AS total_cost,
    ROUND(SUM(shipping_cost) / SUM(weight_kg), 2) AS cost_per_kg,
    ROUND(100.0 * SUM(damaged) / SUM(status = 'Delivered'), 2)
        AS damage_rate_pct,
    ROUND(100.0 * AVG(exception_flag), 2) AS exception_rate_pct
FROM vw_shipment_performance
GROUP BY ship_month;
