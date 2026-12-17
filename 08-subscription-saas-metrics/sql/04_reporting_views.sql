-- 08 Subscription SaaS Metrics: reporting views
-- Definitions live here once so every report agrees: MRR is the sum of
-- subscription_months.mrr for the month, an account is active in a month
-- when it has a panel row, and churn is detected as a missing next month.

DROP VIEW IF EXISTS vw_monthly_mrr;
DROP VIEW IF EXISTS vw_mrr_bridge;
DROP VIEW IF EXISTS vw_account_summary;
DROP VIEW IF EXISTS vw_cohort_retention;

-- Monthly headline: active accounts, MRR, ARPA and month-over-month growth.
CREATE VIEW vw_monthly_mrr AS
WITH monthly AS (
    SELECT
        month,
        COUNT(*) AS active_accounts,
        ROUND(SUM(mrr), 2) AS mrr,
        ROUND(SUM(mrr) / COUNT(*), 2) AS arpa
    FROM subscription_months
    GROUP BY month
)
SELECT
    month,
    active_accounts,
    mrr,
    arpa,
    ROUND(mrr - LAG(mrr) OVER (ORDER BY month), 2) AS mrr_change,
    ROUND(100.0 * (mrr - LAG(mrr) OVER (ORDER BY month))
          / LAG(mrr) OVER (ORDER BY month), 2) AS mrr_growth_pct
FROM monthly;

-- MRR bridge: every month's MRR movement split into new, expansion,
-- contraction and churned MRR. LAG per account classifies continuing
-- accounts. A churn event is booked in the first month the account is
-- absent, at minus its last MRR. The four components sum to the MRR change.
CREATE VIEW vw_mrr_bridge AS
WITH lagged AS (
    SELECT
        account_id,
        month,
        mrr,
        LAG(mrr) OVER (PARTITION BY account_id ORDER BY month) AS prev_mrr
    FROM subscription_months
),
movements AS (
    SELECT
        month,
        SUM(CASE WHEN prev_mrr IS NULL THEN mrr ELSE 0 END) AS new_mrr,
        SUM(CASE WHEN prev_mrr IS NOT NULL AND mrr > prev_mrr
                 THEN mrr - prev_mrr ELSE 0 END) AS expansion_mrr,
        SUM(CASE WHEN prev_mrr IS NOT NULL AND mrr < prev_mrr
                 THEN mrr - prev_mrr ELSE 0 END) AS contraction_mrr,
        0.0 AS churned_mrr
    FROM lagged
    GROUP BY month
    UNION ALL
    SELECT
        date(month, '+1 month') AS month,
        0.0, 0.0, 0.0, -SUM(mrr) AS churned_mrr
    FROM subscription_months s
    WHERE NOT EXISTS (
        SELECT 1 FROM subscription_months n
        WHERE n.account_id = s.account_id
          AND n.month = date(s.month, '+1 month')
    )
      AND s.month < (SELECT MAX(month) FROM subscription_months)
    GROUP BY date(month, '+1 month')
)
SELECT
    month,
    ROUND(SUM(new_mrr), 2) AS new_mrr,
    ROUND(SUM(expansion_mrr), 2) AS expansion_mrr,
    ROUND(SUM(contraction_mrr), 2) AS contraction_mrr,
    ROUND(SUM(churned_mrr), 2) AS churned_mrr,
    ROUND(SUM(new_mrr + expansion_mrr + contraction_mrr + churned_mrr), 2)
        AS net_mrr_change
FROM movements
GROUP BY month;

-- One row per account: lifetime, status, starting vs latest MRR.
CREATE VIEW vw_account_summary AS
WITH bounds AS (SELECT MAX(month) AS last_month FROM subscription_months)
SELECT
    a.account_id,
    a.account_name,
    a.segment,
    a.industry,
    a.country,
    a.signup_month,
    MIN(s.month) AS first_month,
    MAX(s.month) AS last_active_month,
    COUNT(*) AS active_months,
    CASE WHEN MAX(s.month) = (SELECT last_month FROM bounds)
         THEN 'Active' ELSE 'Churned' END AS status,
    ROUND(SUM(s.mrr), 2) AS lifetime_mrr,
    ROUND(AVG(s.mrr), 2) AS avg_monthly_mrr
FROM accounts a
JOIN subscription_months s ON s.account_id = a.account_id
GROUP BY a.account_id, a.account_name, a.segment, a.industry, a.country,
         a.signup_month;

-- Cohort retention: share of each signup-month cohort still active at each
-- month offset since signup (offset 0 = signup month, always 100%).
CREATE VIEW vw_cohort_retention AS
WITH cohorts AS (
    SELECT signup_month, COUNT(*) AS cohort_size
    FROM accounts
    GROUP BY signup_month
),
activity AS (
    SELECT
        a.signup_month,
        (CAST(strftime('%Y', s.month) AS INTEGER)
         - CAST(strftime('%Y', a.signup_month) AS INTEGER)) * 12
        + CAST(strftime('%m', s.month) AS INTEGER)
        - CAST(strftime('%m', a.signup_month) AS INTEGER) AS month_offset,
        COUNT(DISTINCT s.account_id) AS retained_accounts
    FROM accounts a
    JOIN subscription_months s ON s.account_id = a.account_id
    GROUP BY a.signup_month, month_offset
)
SELECT
    act.signup_month AS cohort_month,
    c.cohort_size,
    act.month_offset,
    act.retained_accounts,
    ROUND(100.0 * act.retained_accounts / c.cohort_size, 1) AS retention_pct
FROM activity act
JOIN cohorts c ON c.signup_month = act.signup_month;
