-- 08 Subscription SaaS Metrics: analysis queries
-- Each numbered query answers one business question. Run after
-- 01_schema.sql, 02_seed_data.sql and 04_reporting_views.sql.

-- Q1. How fast is MRR growing month over month, and is growth coming from
-- more accounts or higher revenue per account (ARPA)?
SELECT month, active_accounts, mrr, arpa, mrr_change, mrr_growth_pct
FROM vw_monthly_mrr
ORDER BY month;

-- Q2. MRR bridge: how much of each month's movement is new business,
-- expansion, contraction and churn? (Components sum to the net change.)
SELECT month, new_mrr, expansion_mrr, contraction_mrr, churned_mrr,
       net_mrr_change
FROM vw_mrr_bridge
ORDER BY month;

-- Q3. What is the monthly logo churn rate, overall and by segment?
-- Churned in month M = active in M-1 but absent in M, divided by the
-- accounts active at the start of the month (active in M-1).
WITH churned AS (
    SELECT
        date(s.month, '+1 month') AS churn_month,
        a.segment,
        COUNT(*) AS churned_accounts
    FROM subscription_months s
    JOIN accounts a ON a.account_id = s.account_id
    WHERE NOT EXISTS (
        SELECT 1 FROM subscription_months n
        WHERE n.account_id = s.account_id
          AND n.month = date(s.month, '+1 month')
    )
      AND s.month < (SELECT MAX(month) FROM subscription_months)
    GROUP BY churn_month, a.segment
),
base AS (
    SELECT date(s.month, '+1 month') AS churn_month, a.segment,
           COUNT(*) AS start_accounts
    FROM subscription_months s
    JOIN accounts a ON a.account_id = s.account_id
    WHERE s.month < (SELECT MAX(month) FROM subscription_months)
    GROUP BY churn_month, a.segment
)
SELECT
    b.churn_month,
    b.segment,
    b.start_accounts,
    COALESCE(c.churned_accounts, 0) AS churned_accounts,
    ROUND(100.0 * COALESCE(c.churned_accounts, 0) / b.start_accounts, 2)
        AS logo_churn_pct
FROM base b
LEFT JOIN churned c
  ON c.churn_month = b.churn_month AND c.segment = b.segment
ORDER BY b.churn_month, b.segment;

-- Q4. Net and gross revenue retention (trailing 12 months): of the MRR from
-- accounts active 12 months ago, how much is still here now? NRR includes
-- expansion, GRR caps each account at its starting MRR. Churned accounts
-- contribute zero. This is the standard cohort approximation of NRR.
WITH pairs AS (
    SELECT
        prior.month AS month,
        prior.mrr AS prior_mrr,
        COALESCE(cur.mrr, 0) AS current_mrr
    FROM subscription_months prior
    LEFT JOIN subscription_months cur
      ON cur.account_id = prior.account_id
     AND cur.month = date(prior.month, '+12 months')
    WHERE date(prior.month, '+12 months')
          <= (SELECT MAX(month) FROM subscription_months)
)
SELECT
    date(month, '+12 months') AS month,
    COUNT(*) AS cohort_accounts,
    ROUND(SUM(prior_mrr), 2) AS starting_mrr,
    ROUND(100.0 * SUM(current_mrr) / SUM(prior_mrr), 1) AS nrr_pct,
    ROUND(100.0 * SUM(MIN(current_mrr, prior_mrr)) / SUM(prior_mrr), 1)
        AS grr_pct
FROM pairs
GROUP BY month
ORDER BY month;

-- Q5. ARPA and MRR share by segment in the latest month: where does the
-- money actually come from?
WITH latest AS (
    SELECT s.*, a.segment
    FROM subscription_months s
    JOIN accounts a ON a.account_id = s.account_id
    WHERE s.month = (SELECT MAX(month) FROM subscription_months)
)
SELECT
    segment,
    COUNT(*) AS active_accounts,
    ROUND(SUM(mrr), 2) AS mrr,
    ROUND(100.0 * SUM(mrr) / SUM(SUM(mrr)) OVER (), 1) AS mrr_share_pct,
    ROUND(AVG(mrr), 2) AS arpa,
    ROUND(AVG(seats), 1) AS avg_seats
FROM latest
GROUP BY segment
ORDER BY mrr DESC;

-- Q6. Cohort retention at 3, 6 and 12 months: do newer cohorts retain
-- better than older ones?
SELECT cohort_month, cohort_size, month_offset, retained_accounts,
       retention_pct
FROM vw_cohort_retention
WHERE month_offset IN (0, 3, 6, 12)
ORDER BY cohort_month, month_offset;

-- Q7. Plan mix over time: what share of accounts and MRR sits on each plan,
-- and is the base moving upmarket?
SELECT
    month,
    plan,
    COUNT(*) AS accounts,
    ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (PARTITION BY month), 1)
        AS account_share_pct,
    ROUND(SUM(mrr), 2) AS mrr,
    ROUND(100.0 * SUM(mrr) / SUM(SUM(mrr)) OVER (PARTITION BY month), 1)
        AS mrr_share_pct
FROM subscription_months
GROUP BY month, plan
ORDER BY month,
         CASE plan WHEN 'Starter' THEN 1 WHEN 'Growth' THEN 2
                   WHEN 'Scale' THEN 3 ELSE 4 END;

-- Q8. Expansion vs contraction behaviour: in a typical month, how many
-- continuing accounts grow, shrink or stay flat, and by how much?
WITH lagged AS (
    SELECT
        month, mrr,
        LAG(mrr) OVER (PARTITION BY account_id ORDER BY month) AS prev_mrr
    FROM subscription_months
)
SELECT
    month,
    SUM(CASE WHEN mrr > prev_mrr THEN 1 ELSE 0 END) AS expanding_accounts,
    SUM(CASE WHEN mrr < prev_mrr THEN 1 ELSE 0 END) AS contracting_accounts,
    SUM(CASE WHEN mrr = prev_mrr THEN 1 ELSE 0 END) AS flat_accounts,
    ROUND(AVG(CASE WHEN mrr > prev_mrr
                   THEN 100.0 * (mrr - prev_mrr) / prev_mrr END), 1)
        AS avg_expansion_pct,
    ROUND(AVG(CASE WHEN mrr < prev_mrr
                   THEN 100.0 * (mrr - prev_mrr) / prev_mrr END), 1)
        AS avg_contraction_pct
FROM lagged
WHERE prev_mrr IS NOT NULL
GROUP BY month
ORDER BY month;

-- Q9. Revenue concentration: top 20 accounts in the latest month, with rank
-- and cumulative share of MRR (how exposed are we to losing a few logos?).
WITH latest AS (
    SELECT s.account_id, a.account_name, a.segment, s.plan, s.seats, s.mrr
    FROM subscription_months s
    JOIN accounts a ON a.account_id = s.account_id
    WHERE s.month = (SELECT MAX(month) FROM subscription_months)
)
SELECT
    RANK() OVER (ORDER BY mrr DESC) AS mrr_rank,
    account_name,
    segment,
    plan,
    seats,
    mrr,
    ROUND(100.0 * SUM(mrr) OVER (ORDER BY mrr DESC
          ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW)
          / SUM(mrr) OVER (), 2) AS cumulative_mrr_share_pct
FROM latest
ORDER BY mrr DESC
LIMIT 20;

-- Q10. Lifetime outcome by segment: what share of all signups have churned,
-- and how long and how valuable is the average account?
SELECT
    segment,
    COUNT(*) AS total_accounts,
    SUM(CASE WHEN status = 'Active' THEN 1 ELSE 0 END) AS active_accounts,
    SUM(CASE WHEN status = 'Churned' THEN 1 ELSE 0 END) AS churned_accounts,
    ROUND(100.0 * SUM(CASE WHEN status = 'Churned' THEN 1 ELSE 0 END)
          / COUNT(*), 1) AS pct_churned_to_date,
    ROUND(AVG(active_months), 1) AS avg_active_months,
    ROUND(AVG(lifetime_mrr), 2) AS avg_lifetime_mrr
FROM vw_account_summary
GROUP BY segment
ORDER BY avg_lifetime_mrr DESC;
