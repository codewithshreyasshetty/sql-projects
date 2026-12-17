# 08 — Subscription SaaS Metrics

**Level:** Advanced

A SaaS finance/product analytics project built on a monthly subscription
panel: MRR bridge (new / expansion / contraction / churned), logo churn,
net and gross revenue retention, ARPA by segment, cohort retention and
plan mix — all in SQL, with reconciliation tests proving the bridge ties
back to headline MRR every month.

**Skills practised:** `LAG` window functions · MRR bridge modelling ·
cohort retention · NRR/GRR approximation · segmentation · cumulative
share / concentration · CTEs · reporting views · reconciliation tests

## Business questions

1. How fast is MRR growing, and is it more accounts or higher ARPA?
2. MRR bridge: how much of each month's movement is new business,
   expansion, contraction and churn?
3. What is the monthly logo churn rate, overall and by segment?
4. What are trailing-12-month net (NRR) and gross (GRR) revenue retention?
5. Where does revenue come from — ARPA and MRR share by segment?
6. How well do signup cohorts retain at 3, 6 and 12 months?
7. How is plan mix shifting — is the base moving upmarket?
8. In a typical month, how many accounts expand vs contract, and by how much?
9. How concentrated is revenue in the top 20 accounts?
10. Lifetime outcome by segment: churn share, lifetime, lifetime MRR.

## Dataset

Synthetic data only (deterministic generator, fixed seed — no real
accounts), shaped like a real subscription business:

- **329 accounts** (SMB / Mid-Market / Enterprise) across 8 industries
- **3,662 account-months**, Jan 2025 – Dec 2026 (24 months): one row per
  active account per month with plan (Starter → Enterprise), seats and MRR
- New signups arrive every month; seats expand/contract; accounts upgrade
  plans; a segment-dependent share churns each month (SMB fastest)
- Absence of a panel row after signup = churned. No reactivations and no
  plan downgrades in this dataset (see Limitations)

## Project structure

```text
sql/
  01_schema.sql            accounts + subscription_months panel
  02_seed_data.sql         Generated INSERT statements for the dataset
  03_analysis_queries.sql  10 business questions answered in SQL
  04_reporting_views.sql   vw_monthly_mrr, vw_mrr_bridge,
                           vw_account_summary, vw_cohort_retention
scripts/
  generate_seed_data.py    Regenerates the seed data (fixed random seed)
  build_database.py        Builds saas.db, exports reports/*.csv, prints KPIs
reports/                   CSV exports of the reporting views
tests/                     8 reconciliation/sanity tests
```

## How to run

Requires Python 3 (standard library only — SQLite is built in).

```bash
python3 scripts/build_database.py         # builds saas.db + reports/*.csv + KPI JSON
python3 -m unittest discover -s tests -v  # run the tests (8 tests)
```

Then open `saas.db` in any SQLite browser, or run the queries in
`sql/03_analysis_queries.sql` directly. Definitions live in the views:
MRR, active account, churn (missing next month) and the bridge are defined
once so every report agrees.

## Key results (measured by running the build)

- **Scale and growth:** MRR grew from **$340,725 (Jan 2025, 70 accounts)**
  to **$1,885,472 (Dec 2026, 245 active accounts)** — **+453.4%** over
  24 months, averaging **6.7% month-over-month** over the last 6 months.
  Latest ARPA is **$7,695.80**.
- **The bridge (Feb 2025 – Dec 2026 totals):** new business added
  **$1,004,809**, expansion **$1,019,439**, contraction took back
  **−$312,145** and churn **−$167,356**. Expansion slightly beats new
  business — the existing base is the biggest growth engine. In Dec 2026
  alone: +$39,784 new, +$60,116 expansion, −$29,933 contraction,
  −$1,573 churned = +$68,394 net. Bridge components reconcile exactly to
  the MRR change every month (enforced by tests).
- **Retention:** trailing-12-month **NRR is 136.5%** and **GRR is 87.7%**
  (accounts active Dec 2025, measured Dec 2026; churned = $0, GRR caps
  each account at its starting MRR). Average monthly logo churn over the
  last 6 months is **2.8%**.
- **Segment economics are extreme:** Enterprise is 40 of 245 active
  accounts but **78.5% of MRR** ($1,479,843, ARPA $36,996); Mid-Market is
  19.3% (ARPA $4,329); SMB is 121 accounts but only **2.2% of MRR**
  (ARPA $347). Plan mix mirrors this: Enterprise plan = 17.6% of accounts,
  72.8% of MRR; Starter = 26.5% of accounts, 0.6% of MRR.
- **Churn is an SMB problem:** of all signups to date, **33.1% of SMB**
  accounts have churned (60 of 181) vs 20.8% Mid-Market and **4.8%
  Enterprise** (2 of 42). Average lifetime MRR: Enterprise $449,346 vs
  SMB $3,162.
- **Cohorts:** the Jan 2025 cohort (70 accounts) retained 91.4% at
  3 months, 87.1% at 6 months and **78.6% at 12 months**.
- **Concentration:** the single largest account is $92,463 MRR (4.9% of
  total); the top 4 accounts together are 17.5% of MRR — losing a handful
  of Enterprise logos would erase months of SMB acquisition.

## Limitations

- Synthetic simulation: churn hazards, seat dynamics and pricing are
  invented parameters, so absolute levels (e.g. NRR 136.5%) illustrate the
  method, not a real company.
- No reactivations, downgrades, discounts, annual billing or
  mid-month starts/cancellations — the panel is month-granular.
- NRR/GRR are the standard cohort approximation over a 12-month window,
  not a finance-audited definition.

## What I learned

- The MRR bridge is just `LAG` per account plus a churn event booked in
  the first absent month — and it must be tested against headline MRR,
  because a bridge that doesn't tie out is worse than no bridge.
- Defining churn as "missing next month" only works if the panel has no
  gaps; a test asserts active months equal the first-to-last span.
- Segment mix can make headline ARPA meaningless: overall ARPA ($7,696)
  describes almost no actual account in this base.
