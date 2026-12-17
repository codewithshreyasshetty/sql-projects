-- Analysis queries. Each query answers one business question.
-- Run sql/01_schema.sql, sql/02_seed_data.sql and sql/04_reporting_views.sql first.
-- Funnel: Lead -> Qualified -> Demo -> Opportunity -> Customer.
-- CAC = spend / customers. ROAS = attributed first-year revenue / spend.

-- Q1. Funnel conversion by channel: where does each channel's funnel leak?
SELECT *
FROM vw_funnel_by_channel
ORDER BY lead_to_customer_pct DESC;

-- Q2. Channel economics: spend, CAC and ROAS side by side. Cheap leads are
--     not the same as cheap customers.  (joins + aggregation)
SELECT
    c.channel,
    COUNT(DISTINCT c.campaign_id) AS campaigns,
    ROUND(SUM(c.spend), 2) AS spend,
    SUM(p.leads) AS leads,
    SUM(p.customers) AS customers,
    ROUND(SUM(c.spend) / SUM(p.leads), 2) AS cost_per_lead,
    ROUND(SUM(c.spend) / NULLIF(SUM(p.customers), 0), 2) AS cac,
    ROUND(SUM(p.revenue), 2) AS revenue,
    ROUND(SUM(p.revenue) / SUM(c.spend), 2) AS roas,
    ROUND(SUM(p.revenue) / NULLIF(SUM(p.customers), 0), 2) AS revenue_per_customer
FROM campaigns c
JOIN vw_campaign_performance p ON p.campaign_id = c.campaign_id
GROUP BY c.channel
ORDER BY roas DESC;

-- Q3. Best campaign in each channel by ROAS, and how far ahead of the
--     channel average it is.  (RANK + AVG window functions)
WITH ranked AS (
    SELECT
        *,
        RANK() OVER (PARTITION BY channel ORDER BY roas DESC) AS rank_in_channel,
        ROUND(AVG(roas) OVER (PARTITION BY channel), 2) AS channel_avg_roas
    FROM vw_campaign_performance
    WHERE customers >= 3
)
SELECT channel, campaign_name, spend, leads, customers, cac, roas, channel_avg_roas
FROM ranked
WHERE rank_in_channel = 1
ORDER BY roas DESC;

-- Q4. Drop-off analysis: how many leads stall at each stage, overall and as
--     a share of all leads?  (conditional aggregation)
SELECT
    furthest_stage,
    COUNT(*) AS leads_stalled_here,
    ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 1) AS share_of_all_leads_pct
FROM vw_lead_funnel
GROUP BY furthest_stage
ORDER BY CASE furthest_stage
             WHEN 'Lead' THEN 1 WHEN 'Qualified' THEN 2 WHEN 'Demo' THEN 3
             WHEN 'Opportunity' THEN 4 ELSE 5 END;

-- Q5. Time to convert: average days spent in each funnel stage for leads
--     that became customers, by channel. Where does the cycle drag?
SELECT
    channel,
    SUM(is_customer) AS customers,
    ROUND(AVG(days_to_convert), 1) AS avg_total_days,
    ROUND(AVG(julianday(qualified_date) - julianday(lead_date)), 1) AS avg_days_to_qualify,
    ROUND(AVG(julianday(demo_date) - julianday(qualified_date)), 1) AS avg_days_qualified_to_demo,
    ROUND(AVG(julianday(opportunity_date) - julianday(demo_date)), 1) AS avg_days_demo_to_opportunity,
    ROUND(AVG(julianday(customer_date) - julianday(opportunity_date)), 1) AS avg_days_opportunity_to_customer
FROM vw_lead_funnel
WHERE is_customer = 1
GROUP BY channel
ORDER BY avg_total_days;

-- Q6. Monthly funnel trend with month-over-month change in leads and
--     customers. Recent months look weaker because their leads have had
--     less time to convert.  (time analysis + LAG)
WITH monthly AS (
    SELECT
        lead_month,
        COUNT(*) AS leads,
        SUM(is_customer) AS customers,
        ROUND(100.0 * SUM(is_customer) / COUNT(*), 2) AS lead_to_customer_pct,
        ROUND(SUM(revenue), 2) AS revenue
    FROM vw_lead_funnel
    GROUP BY lead_month
)
SELECT
    lead_month,
    leads,
    leads - LAG(leads) OVER (ORDER BY lead_month) AS leads_change_vs_prev,
    customers,
    lead_to_customer_pct,
    revenue
FROM monthly
ORDER BY lead_month;

-- Q7. Campaign efficiency segments: scale, fix or kill?
--     (CASE segmentation against overall medians approximated by averages)
WITH benchmarks AS (
    SELECT AVG(cac) AS avg_cac, AVG(roas) AS avg_roas
    FROM vw_campaign_performance WHERE customers > 0
),
segmented AS (
    SELECT
        p.*,
        CASE
            WHEN p.customers = 0 THEN 'No customers - kill or fix tracking'
            WHEN p.roas >= b.avg_roas AND p.cac <= b.avg_cac THEN 'Scale up'
            WHEN p.roas >= b.avg_roas THEN 'Profitable but pricey'
            WHEN p.cac <= b.avg_cac THEN 'Cheap but low value'
            ELSE 'Underperforming'
        END AS segment
    FROM vw_campaign_performance p CROSS JOIN benchmarks b
)
SELECT
    segment,
    COUNT(*) AS campaigns,
    ROUND(SUM(spend), 2) AS spend,
    SUM(customers) AS customers,
    ROUND(SUM(revenue), 2) AS revenue,
    ROUND(SUM(revenue) / SUM(spend), 2) AS segment_roas
FROM segmented
GROUP BY segment
ORDER BY segment_roas DESC;

-- Q8. Budget discipline: which campaigns overspent or left budget unused,
--     and did spending more of the budget buy better ROAS?
SELECT
    campaign_name,
    channel,
    budget,
    spend,
    budget_used_pct,
    CASE WHEN budget_used_pct > 100 THEN 'Overspent'
         WHEN budget_used_pct < 85 THEN 'Underspent'
         ELSE 'On budget' END AS budget_status,
    customers,
    roas
FROM vw_campaign_performance
ORDER BY budget_used_pct DESC;

-- Q9. Spend concentration (Pareto): how much spend sits in the top campaigns
--     and what share of customers do they deliver?  (cumulative window sums)
WITH ranked AS (
    SELECT
        campaign_name,
        channel,
        spend,
        customers,
        revenue,
        ROW_NUMBER() OVER (ORDER BY spend DESC) AS spend_rank
    FROM vw_campaign_performance
)
SELECT
    spend_rank,
    campaign_name,
    channel,
    spend,
    ROUND(100.0 * SUM(spend) OVER (ORDER BY spend_rank) / SUM(spend) OVER (), 1)
        AS cumulative_spend_share_pct,
    customers,
    ROUND(100.0 * SUM(customers) OVER (ORDER BY spend_rank) / SUM(customers) OVER (), 1)
        AS cumulative_customer_share_pct
FROM ranked
ORDER BY spend_rank
LIMIT 10;

-- Q10. Lead quality by channel over time: conversion rate for leads captured
--      in H1 2025 vs H2 2025 vs 2026, mature cohorts only in spirit.
--      (period segmentation)
SELECT
    channel,
    CASE WHEN lead_month < '2025-07' THEN '2025 H1'
         WHEN lead_month < '2026-01' THEN '2025 H2'
         ELSE '2026' END AS period,
    COUNT(*) AS leads,
    SUM(is_customer) AS customers,
    ROUND(100.0 * SUM(is_customer) / COUNT(*), 2) AS lead_to_customer_pct,
    ROUND(AVG(days_to_convert), 1) AS avg_days_to_convert
FROM vw_lead_funnel
GROUP BY channel, period
ORDER BY channel, period;
