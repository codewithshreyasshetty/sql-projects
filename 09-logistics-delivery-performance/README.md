# 09 — Logistics Delivery Performance

**Level:** Intermediate–Advanced

Carrier and lane performance analytics over 2,600 shipments: on-time
percentage, late-day distribution, cost per kg, damage/exception rates,
transit-time percentiles and monthly carrier rankings — with the
denominator discipline real logistics reporting needs (in-transit and
lost shipments never count as "late" or "on time").

**Skills practised:** joins · CTEs · window functions (`RANK`, rolling
averages, `ROW_NUMBER` percentiles) · distribution bucketing ·
segmentation by carrier/lane/service · time-series trend · reporting
views · reconciliation tests

## Business questions

1. Which carrier is most reliable, and what do we pay for it?
2. Monthly trend: is performance improving, and what happens in peak season?
3. When shipments are late, how late are they (late-day distribution)?
4. Cost per kg by lane — which lanes are expensive, and are they on time?
5. Which are the worst lanes by on-time performance?
6. Damage and exception rates by carrier; what does an exception do to on-time?
7. Transit-time p50/p90 by carrier (what should the promise be set against?)
8. Is Express service worth its premium?
9. Best and worst carrier × lane combinations.
10. Monthly carrier ranking with a 3-month rolling on-time rate.

## Dataset

Synthetic data only (deterministic generator, fixed seed — no real
shipments), shaped like a real carrier extract:

- **2,600 shipments**, 1 Jan 2025 – 15 Dec 2026, across **5 carriers**
  (Express / National / Regional) and **12 Indian city-pair lanes**
- Each shipment: service level (Standard / Express / Economy), ship date,
  promised date, delivered date, weight, shipping cost, damage and
  exception flags, status (Delivered / In Transit / Lost)
- Baked-in patterns: carriers differ in reliability, price and damage
  rate; longer lanes cost more per kg; Nov–Dec peak delays deliveries;
  exceptions add transit days

## Project structure

```text
sql/
  01_schema.sql            carriers + shipments
  02_seed_data.sql         Generated INSERT statements for the dataset
  03_analysis_queries.sql  10 business questions answered in SQL
  04_reporting_views.sql   vw_shipment_performance, vw_carrier_scorecard,
                           vw_lane_performance, vw_monthly_delivery_trend
scripts/
  generate_seed_data.py    Regenerates the seed data (fixed random seed)
  build_database.py        Builds logistics.db, exports reports/*.csv, prints KPIs
reports/                   CSV exports of the reporting views
tests/                     8 reconciliation/sanity tests
```

## How to run

Requires Python 3 (standard library only — SQLite is built in).

```bash
python3 scripts/build_database.py         # builds logistics.db + reports/*.csv + KPI JSON
python3 -m unittest discover -s tests -v  # run the tests (8 tests)
```

Then open `logistics.db` in any SQLite browser, or run the queries in
`sql/03_analysis_queries.sql` directly. On-time, late days and transit
time are defined once in `vw_shipment_performance`.

## Key results (measured by running the build)

- **Overall:** 2,600 shipments — 2,584 delivered, 3 in transit, 13 lost.
  **On-time rate 83.6%**, average transit **2.72 days**, total shipping
  cost **$21,159.04** at **$1.11 per kg**, damage rate **1.32%**,
  exception rate **4.58%**.
- **Reliability has a price:** SwiftLine Express is best at **91.4%
  on-time** but costs **$1.55/kg**; BudgetHaul is cheapest at **$0.78/kg**
  but only **73.3% on-time** — an 18-point reliability gap for half the
  unit cost. MetroQuick (86.8%, $1.14/kg) is the middle option.
- **Peak season hurts:** average on-time in Nov–Dec months is **75.7%**
  vs **84.7%** in other months — a 9-point seasonal drop to plan capacity
  and customer promises around.
- **Lateness distribution:** 83.6% on time/early, 4.8% one day late, 4.6%
  two days, 2.2% three days, 3.1% four–five days and **1.5% six or more
  days late** (40 shipments) — the tail is where refunds and churn live.
- **Worst lanes:** Kolkata → Guwahati (**77.1%** on-time) and
  Delhi → Kolkata (79.3%, also the most expensive at **$1.62/kg** and
  slowest at 4.25 days average transit).
- **Damage follows the cheap carrier:** BudgetHaul damages **2.36%** of
  delivered shipments vs SwiftLine's **0.19%**. Every shipment with an
  exception flag was late (0% on-time with exception vs 77–94% without,
  by carrier) — exception handling is a direct on-time lever.
- **Percentiles vs averages:** p50 transit is 2–3 days for every carrier,
  but p90 separates them: MetroQuick and SwiftLine at **4 days**,
  NationalPost, BudgetHaul and RoadRunner at **5 days** (max 13 days).
  Promises set on the average will be broken by design.
- **Express paradox:** Express averages 2.04 transit days at $1.55/kg but
  is only **82.4% on-time** — *below* Economy (84.5%, 3.68 days,
  $0.78/kg) — because the Express promise is tighter. On-time rate
  measures the promise, not just the speed.

## Limitations

- Synthetic simulation: carrier reliability, lane costs and the peak-season
  effect are invented parameters; levels illustrate method, not a real
  network.
- Dates are day-granular (no timestamps, cut-off times or time zones),
  and cost is a single freight charge — no fuel surcharge, insurance or
  returns modelling.
- Percentiles use the nearest-rank position via `ROW_NUMBER` (SQLite has
  no percentile function); fine at this volume, approximate by design.

## What I learned

- Denominator discipline is the whole game: `AVG(on_time)` with NULLs for
  undelivered shipments silently does the right thing, but only because
  the view defines it that way once — and a test pins that behaviour.
- On-time % alone misleads: it must sit next to cost/kg, transit
  percentiles and the promise tightness (the Express paradox).
- Carrier × lane cuts find problems the carrier average hides.
