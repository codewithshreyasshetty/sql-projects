-- 08 Subscription SaaS Metrics: schema
-- Grain: one row per account per month in subscription_months while the
-- account is active. Absence of a row after an account has started means
-- the account has churned (no reactivations in this dataset).

DROP TABLE IF EXISTS subscription_months;
DROP TABLE IF EXISTS accounts;

CREATE TABLE accounts (
    account_id   INTEGER PRIMARY KEY,
    account_name TEXT NOT NULL,
    segment      TEXT NOT NULL CHECK (segment IN ('SMB', 'Mid-Market', 'Enterprise')),
    industry     TEXT NOT NULL,
    country      TEXT NOT NULL,
    signup_month TEXT NOT NULL  -- first day of month, YYYY-MM-01
);

CREATE TABLE subscription_months (
    account_id INTEGER NOT NULL REFERENCES accounts (account_id),
    month      TEXT NOT NULL,   -- first day of month, YYYY-MM-01
    plan       TEXT NOT NULL CHECK (plan IN ('Starter', 'Growth', 'Scale', 'Enterprise')),
    seats      INTEGER NOT NULL CHECK (seats > 0),
    mrr        REAL NOT NULL CHECK (mrr > 0),  -- monthly recurring revenue, USD
    PRIMARY KEY (account_id, month)
);

CREATE INDEX idx_sub_month ON subscription_months (month);
CREATE INDEX idx_sub_plan ON subscription_months (plan);
CREATE INDEX idx_accounts_segment ON accounts (segment);
CREATE INDEX idx_accounts_signup ON accounts (signup_month);
