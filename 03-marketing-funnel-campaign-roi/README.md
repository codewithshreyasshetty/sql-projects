# 03 — Marketing Funnel & Campaign ROI

**Level:** Intermediate–Advanced

Full-funnel marketing analysis for a B2B SaaS business: where do leads drop
out, which channels produce cheap *customers* (not just cheap leads), which
campaigns deserve more budget, and how long does conversion take?

**Skills practised:** funnel conversion analysis · CAC / ROAS / cost-per-lead ·
drop-off analysis · time-to-convert · campaign ranking (`RANK`) · Pareto /
cumulative share · efficiency segmentation · joins, CTEs, window functions

## Business questions

1. How does each channel convert at every funnel stage
   (Lead → Qualified → Demo → Opportunity → Customer), and where does it leak? (Q1, Q4)
2. What are CAC and ROAS by channel — do cheap leads mean cheap customers? (Q2)
3. What is the best campaign in each channel, and which campaigns should be
   scaled, fixed or killed? (Q3, Q7)
4. How long does a lead take to become a customer, and which stage drags? (Q5)
5. How are lead volume and conversion trending month by month? (Q6, Q10)
6. Are campaigns spending their budgets, and how concentrated is spend? (Q8, Q9)

## Dataset

Synthetic data generated deterministically (`scripts/generate_seed_data.py`,
fixed seed — no real customer data), shaped like a CRM + ads extract:

- **30 campaigns** across 6 channels (Paid Search, Paid Social, Email,
  Content / SEO, Webinar, Referral), Jan 2025 – mid 2026, with budget, spend,
  impressions and clicks
- **5,742 leads**, each with nullable stage timestamps
  (`qualified_date`, `demo_date`, `opportunity_date`, `customer_date`) — a
  lead's furthest stage and time-to-convert are derived from which timestamps
  exist. Revenue is first-year revenue, recorded only for customers
- Channels trade off volume vs quality by design: Paid Social / Content
  generate many cheap, low-converting leads; Webinar / Referral generate few
  expensive, high-converting ones. Spend sometimes undershoots or overshoots
  budget (74.0%–107.2% of budget used)

Definitions: **CAC** = spend ÷ customers acquired. **ROAS** = attributed
first-year revenue ÷ spend. **Cost per lead** = spend ÷ leads.

## Key results (measured by running the project)

| Metric | Value |
|---|---|
| Campaigns / leads / customers | 30 / 5,742 / 288 |
| Total spend | $245,365.53 |
| Attributed first-year revenue | $688,348.03 |
| Blended CAC | $851.96 |
| Blended ROAS | 2.81 |
| Lead → customer conversion | 5.02% |
| Best-converting channel | Webinar, 12.2% lead → customer |
| Average time to convert | 44.4 days |

Insights from the analysis queries:

- **Cheap leads ≠ cheap customers.** Paid Social has the second-cheapest
  leads ($33.58) but the *most expensive* customers (CAC $1,405.87) and a
  ROAS of just 1.00 — it barely breaks even on first-year revenue despite
  being the largest lead source (1,633 leads, 2.39% conversion). Email is
  the opposite: cheapest leads ($18.13), cheapest customers (CAC $314.26),
  best ROAS (6.30).
- **High-intent channels convert 5× better.** Webinar (12.2%) and Referral
  (9.76%) lead-to-customer rates dwarf Paid Social (2.39%) and Content / SEO
  (3.60%), but at small volume — the growth question is whether they scale.
- **The biggest leak is at the top:** 54.1% of all leads never even qualify,
  and another 23.4% stall after qualifying. Only 5.0% become customers, so
  lead-quality/qualification improvements beat bottom-funnel tweaks.
- **Best campaigns are far ahead of their channel.** E.g. "Email – Spring
  Launch May 2025" returned ROAS 10.39 (CAC $187.00) vs the Email channel
  average of 6.30; the best Paid Social campaign still only reached 2.21.
- **Worst campaigns destroy value:** three campaigns returned ROAS ≤ 0.50,
  including a Content campaign that spent $6,615.11 for a single customer
  (ROAS 0.24).
- **Budget discipline is loose:** 9 of 30 campaigns overspent budget and 11
  used under 85% of it.

## Project structure

```text
sql/
  01_schema.sql            Campaigns + leads with funnel stage timestamps
  02_seed_data.sql         Generated INSERT statements for the dataset
  03_analysis_queries.sql  10 business questions answered in SQL
  04_reporting_views.sql   Lead funnel, campaign performance, channel funnel views
scripts/
  generate_seed_data.py    Regenerates the seed data (fixed random seed)
  build_database.py        Builds marketing.db, exports reports/*.csv, prints KPI JSON
reports/                   CSV exports of the reporting views
tests/                     8 sanity tests (funnel monotonicity, CAC/ROAS, reconciliation)
```

## How to run

Requires Python 3 (standard library only — SQLite is built in).

```bash
python3 scripts/build_database.py         # builds marketing.db + reports/*.csv, prints KPIs
python3 -m unittest discover -s tests -v  # run the sanity tests
```

Then open `marketing.db` in any SQLite browser, or run the queries in
`sql/03_analysis_queries.sql` directly. The SQL ports to PostgreSQL / MySQL
with minor date-function changes.

## Reporting views

| View | Purpose |
|------|---------|
| `vw_lead_funnel` | One row per lead: stage flags, furthest stage, days to convert |
| `vw_campaign_performance` | Per-campaign funnel counts, CPL, CAC, ROAS, budget use, CTR |
| `vw_funnel_by_channel` | Stage counts and stage-to-stage conversion % per channel |

## Limitations

- Synthetic data: channel quality differences are built into the generator,
  so findings demonstrate method, not a real business.
- Single-touch (first-campaign) attribution: each lead belongs to exactly one
  campaign, so multi-touch journeys are not modelled.
- Revenue is first-year revenue only; ROAS/CAC payback would look better with
  multi-year LTV, and worse after sales costs.
- Recent leads have had less time to convert (right-censoring), so the most
  recent months in Q6/Q10 understate true conversion.
