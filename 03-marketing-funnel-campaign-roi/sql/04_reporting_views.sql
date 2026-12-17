-- Reporting views: funnel, CAC and ROAS definitions in one place.
-- Funnel stages: Lead -> Qualified -> Demo -> Opportunity -> Customer.
-- CAC = spend / customers acquired. ROAS = attributed revenue / spend.

DROP VIEW IF EXISTS vw_funnel_by_channel;
DROP VIEW IF EXISTS vw_campaign_performance;
DROP VIEW IF EXISTS vw_lead_funnel;

-- One row per lead with stage flags, furthest stage reached and timings.
CREATE VIEW vw_lead_funnel AS
SELECT
    l.lead_id,
    l.campaign_id,
    c.campaign_name,
    c.channel,
    l.lead_date,
    substr(l.lead_date, 1, 7) AS lead_month,
    l.qualified_date,
    l.demo_date,
    l.opportunity_date,
    l.customer_date,
    CASE
        WHEN l.customer_date IS NOT NULL THEN 'Customer'
        WHEN l.opportunity_date IS NOT NULL THEN 'Opportunity'
        WHEN l.demo_date IS NOT NULL THEN 'Demo'
        WHEN l.qualified_date IS NOT NULL THEN 'Qualified'
        ELSE 'Lead'
    END AS furthest_stage,
    (l.qualified_date IS NOT NULL) AS is_qualified,
    (l.demo_date IS NOT NULL) AS is_demo,
    (l.opportunity_date IS NOT NULL) AS is_opportunity,
    (l.customer_date IS NOT NULL) AS is_customer,
    CASE WHEN l.customer_date IS NOT NULL
         THEN CAST(julianday(l.customer_date) - julianday(l.lead_date) AS INTEGER)
    END AS days_to_convert,
    l.revenue
FROM leads l
JOIN campaigns c ON c.campaign_id = l.campaign_id;

-- One row per campaign with full-funnel economics.
CREATE VIEW vw_campaign_performance AS
SELECT
    c.campaign_id,
    c.campaign_name,
    c.channel,
    c.start_date,
    c.end_date,
    c.budget,
    c.spend,
    ROUND(100.0 * c.spend / c.budget, 1) AS budget_used_pct,
    c.impressions,
    c.clicks,
    ROUND(100.0 * c.clicks / NULLIF(c.impressions, 0), 2) AS ctr_pct,
    COUNT(l.lead_id) AS leads,
    COALESCE(SUM(l.is_qualified), 0) AS qualified,
    COALESCE(SUM(l.is_demo), 0) AS demos,
    COALESCE(SUM(l.is_opportunity), 0) AS opportunities,
    COALESCE(SUM(l.is_customer), 0) AS customers,
    ROUND(COALESCE(SUM(l.revenue), 0), 2) AS revenue,
    ROUND(c.spend / NULLIF(COUNT(l.lead_id), 0), 2) AS cost_per_lead,
    ROUND(c.spend / NULLIF(SUM(l.is_customer), 0), 2) AS cac,
    ROUND(COALESCE(SUM(l.revenue), 0) / NULLIF(c.spend, 0), 2) AS roas,
    ROUND(100.0 * SUM(l.is_customer) / NULLIF(COUNT(l.lead_id), 0), 2) AS lead_to_customer_pct,
    ROUND(AVG(l.days_to_convert), 1) AS avg_days_to_convert
FROM campaigns c
LEFT JOIN vw_lead_funnel l ON l.campaign_id = c.campaign_id
GROUP BY c.campaign_id, c.campaign_name, c.channel, c.start_date, c.end_date,
         c.budget, c.spend, c.impressions, c.clicks;

-- Funnel totals and stage conversion rates per channel.
CREATE VIEW vw_funnel_by_channel AS
SELECT
    channel,
    COUNT(*) AS leads,
    SUM(is_qualified) AS qualified,
    SUM(is_demo) AS demos,
    SUM(is_opportunity) AS opportunities,
    SUM(is_customer) AS customers,
    ROUND(100.0 * SUM(is_qualified) / COUNT(*), 1) AS lead_to_qualified_pct,
    ROUND(100.0 * SUM(is_demo) / NULLIF(SUM(is_qualified), 0), 1) AS qualified_to_demo_pct,
    ROUND(100.0 * SUM(is_opportunity) / NULLIF(SUM(is_demo), 0), 1) AS demo_to_opportunity_pct,
    ROUND(100.0 * SUM(is_customer) / NULLIF(SUM(is_opportunity), 0), 1) AS opportunity_to_customer_pct,
    ROUND(100.0 * SUM(is_customer) / COUNT(*), 2) AS lead_to_customer_pct,
    ROUND(SUM(revenue), 2) AS revenue,
    ROUND(AVG(days_to_convert), 1) AS avg_days_to_convert
FROM vw_lead_funnel
GROUP BY channel;
