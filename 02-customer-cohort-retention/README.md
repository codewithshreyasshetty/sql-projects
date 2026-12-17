# 02 — Customer Cohort & Retention Analysis

**Level:** Intermediate–Advanced

Cohort analysis of a subscription-style e-commerce business: how long do
customers keep buying after signup, which acquisition channels bring customers
who stay, what is a cohort worth, and who is about to churn?

**Skills practised:** cohort analysis · retention matrices · lifetime value ·
churn-risk segmentation · joins · CTEs · window functions (`LAG`, `NTILE`,
`ROW_NUMBER`) · conditional aggregation (pivoting) · handling right-censoring

## Business questions

1. What share of each monthly signup cohort is still buying 1, 3, 6 and 12
   months later? (Q1)
2. Which acquisition channels retain best — and is that the same ranking as
   lifetime value? (Q2, Q5)
3. What is a cohort worth per signup, compared over a fixed 6-month window so
   young cohorts are not unfairly penalised? (Q3, Q4)
4. Who is drifting away (churn risk by days since last order), and how much
   historical revenue sits in each risk band? (Q6)
5. Is revenue growth coming from new customers or the existing base? (Q7)
6. How fast do customers place a second order, and how concentrated is
   revenue across customers? (Q8, Q9)

## Dataset

Synthetic data generated deterministically (`scripts/generate_seed_data.py`,
fixed seed — no real customer data), shaped like a real extract:

- **794 customers** in 12 monthly signup cohorts (Jan–Dec 2025), growing from
  44 signups in Jan 2025 to 87 in Dec 2025, across 6 acquisition channels
- **2,455 orders** through Jun 2026, of which **2,310 are Completed** —
  Cancelled/Refunded orders are included so queries must filter status, and
  **only Completed orders count as purchases or revenue**
- Channels differ in quality by design (Referral customers repeat more and
  spend more per order than Paid Social / Affiliate), repeat probability
  decays with cohort age, and 86 customers (10.8%) never place an order
- Cohort = signup month; period index = whole months since signup month.
  Late cohorts are right-censored (fewer observable periods), which the
  channel-retention view handles by only counting eligible customers in each
  period's denominator

## Key results (measured by running the project)

| Metric | Value |
|---|---|
| Customers / cohorts | 794 / 12 |
| Completed orders | 2,310 |
| Total revenue (Jan 2025 – Jun 2026) | $185,877.04 |
| Repeat purchase rate (buyers with ≥2 orders) | 83.6% |
| Lifetime revenue per signup | $234.10 |
| Best month-6 retention | Referral, 21.8% |

Insights from the analysis queries:

- **Channel quality varies ~3×.** Referral customers are worth $379.84 per
  signup vs $121.02 for Affiliate, with month-6 retention of 21.8% vs 10.1%
  (Paid Social: $148.08 and 10.4%). Acquisition spend should be judged on
  retained value, not signup volume — Paid Social is the second-largest
  channel by signups (163) but second-worst by value.
- **Retention decays fast, then flattens.** Month-0 activation is 75–83% per
  cohort; by month 6 only 7–18% of a cohort is active in that month, and the
  best channel (Referral) still holds 16.7% at month 12 vs 3.2% for Paid
  Social.
- **Returning customers drive revenue:** 70.4% of all revenue comes from
  repeat orders, not first orders.
- **Churn-risk pool is large:** 227 customers are "At risk" (121–240 days
  since last order) and 186 "Dormant" (>240 days), together representing
  $87,167.25 of historical revenue — the obvious win-back target list.
- **Revenue is moderately concentrated:** the top customer decile accounts
  for 23.0% of revenue, the top three deciles for 54.2%.
- **No clear cohort-quality trend:** fixed-window 6-month LTV per signup
  ranges $135.21–$209.53 across cohorts with no upward/downward drift, even
  as cohort size roughly doubled — growth has not diluted quality.

## Project structure

```text
sql/
  01_schema.sql            Customers + orders, constraints, indexes
  02_seed_data.sql         Generated INSERT statements for the dataset
  03_analysis_queries.sql  10 business questions answered in SQL
  04_reporting_views.sql   Cohort retention, LTV, channel retention views
scripts/
  generate_seed_data.py    Regenerates the seed data (fixed random seed)
  build_database.py        Builds cohort.db, exports reports/*.csv, prints KPI JSON
reports/                   CSV exports of the reporting views
tests/                     8 sanity tests (reconciliation, retention bounds, queries run)
```

## How to run

Requires Python 3 (standard library only — SQLite is built in).

```bash
python3 scripts/build_database.py         # builds cohort.db + reports/*.csv, prints KPIs
python3 -m unittest discover -s tests -v  # run the sanity tests
```

Then open `cohort.db` in any SQLite browser, or run the queries in
`sql/03_analysis_queries.sql` directly. The SQL ports to PostgreSQL / MySQL
with minor date-function changes.

## Reporting views

| View | Purpose |
|------|---------|
| `vw_completed_orders` | Completed orders tagged with cohort month and period index |
| `vw_cohort_retention` | Retention matrix in long form: active customers, retention %, revenue per cohort × period |
| `vw_customer_ltv` | Orders, lifetime revenue, first/last order per customer (never-buyers included) |
| `vw_channel_retention` | Retention by channel × period, censoring-aware denominators |
| `vw_monthly_new_returning` | Monthly revenue split into first-ever vs repeat orders |

## Limitations

- Synthetic data: channel quality differences are built into the generator,
  so the findings demonstrate method, not a real business.
- No new signups after Dec 2025, so 2026 new-customer revenue collapses by
  construction — read the new-vs-returning split for 2025, or as a
  "what if acquisition stopped" scenario.
- Retention is "active in that calendar month", not survival analysis;
  customers can skip a month and return.
- LTV is observed revenue to date, not a predictive/CLV model, and ignores
  acquisition cost and margin.
