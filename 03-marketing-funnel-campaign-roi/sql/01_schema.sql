-- Marketing funnel & campaign ROI schema (SQLite dialect).
-- Funnel stages: Lead -> Qualified (MQL) -> Demo -> Opportunity -> Customer.
-- A lead's stage timestamps are NULL until the lead reaches that stage, so
-- conversion and time-to-convert are derived from which timestamps exist.
PRAGMA foreign_keys = ON;

DROP TABLE IF EXISTS leads;
DROP TABLE IF EXISTS campaigns;

CREATE TABLE campaigns (
    campaign_id   INTEGER PRIMARY KEY,
    campaign_name TEXT NOT NULL,
    channel       TEXT NOT NULL CHECK (channel IN
        ('Paid Search', 'Paid Social', 'Email', 'Content / SEO', 'Webinar', 'Referral')),
    start_date    TEXT NOT NULL,  -- ISO date YYYY-MM-DD
    end_date      TEXT NOT NULL,
    budget        REAL NOT NULL CHECK (budget >= 0),
    spend         REAL NOT NULL CHECK (spend >= 0),
    impressions   INTEGER NOT NULL CHECK (impressions >= 0),
    clicks        INTEGER NOT NULL CHECK (clicks >= 0),
    CHECK (end_date >= start_date)
);

CREATE TABLE leads (
    lead_id        INTEGER PRIMARY KEY,
    campaign_id    INTEGER NOT NULL REFERENCES campaigns (campaign_id),
    lead_date      TEXT NOT NULL,  -- ISO date the lead was captured
    qualified_date TEXT,           -- reached MQL
    demo_date      TEXT,           -- booked / attended a demo
    opportunity_date TEXT,         -- became a sales opportunity
    customer_date  TEXT,           -- converted to paying customer
    revenue        REAL NOT NULL DEFAULT 0 CHECK (revenue >= 0)  -- first-year revenue, customers only
);

CREATE INDEX idx_leads_campaign ON leads (campaign_id);
CREATE INDEX idx_leads_date     ON leads (lead_date);
CREATE INDEX idx_campaigns_channel ON campaigns (channel);
