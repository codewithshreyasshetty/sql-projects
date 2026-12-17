# 01 — SQL Data Analyst Portfolio Project

**Level:** Intermediate

A portfolio-style analytics project that demonstrates how to explore a
dataset, identify trends, and turn findings into useful reports. It builds
reusable SQL queries and reporting views, then explains the business insights
behind the results.

**Skills practised:** time-based analysis · cumulative metrics · performance
analysis · segmentation · joins · CTEs · window functions

## Dataset

Synthetic e-commerce / retail sales data (generated deterministically, no real
customer data), shaped like a real sales extract:

- 120 customers across Consumer / SMB / Enterprise segments and 5 regions
- 24 products across Electronics, Home, Office, and Fitness
- 884 orders (815 completed) with 2,172 order lines, Jan 2025 – Nov 2026
- Cancelled and returned orders are included so queries must handle order
  status correctly — **only Completed orders count as revenue**

## Project structure

```text
sql/
  01_schema.sql            Tables, constraints, indexes
  02_seed_data.sql         Generated INSERT statements for the dataset
  03_analysis_queries.sql  10 business questions answered in SQL
  04_reporting_views.sql   Reusable reporting views
scripts/
  generate_seed_data.py    Regenerates the seed data (fixed random seed)
  build_database.py        Builds sales.db and exports reports/*.csv
reports/                   CSV exports of the reporting views
tests/                     Sanity tests (views reconcile, queries run)
```

## How to run

Requires Python 3 (standard library only — SQLite is built in).

```bash
python3 scripts/build_database.py        # builds sales.db + reports/*.csv
python3 -m unittest discover -s tests -v # run the sanity tests
```

Then open `sales.db` in any SQLite browser, or run the queries in
`sql/03_analysis_queries.sql` directly. The SQL uses standard joins, CTEs,
and window functions, so it ports to PostgreSQL / MySQL with minor
date-function changes.

## Reporting views

| View | Purpose |
|------|---------|
| `vw_order_revenue` | One row per completed order line; revenue and profit defined once |
| `vw_monthly_sales` | Monthly orders, customers, revenue, profit, average order value |
| `vw_customer_summary` | Lifetime orders / revenue / profit per customer |
| `vw_product_performance` | Units, revenue, profit, and margin per product |
| `vw_category_performance` | Revenue, profit, margin, and revenue share per category |

## Key insights

All figures below come from the queries in `sql/03_analysis_queries.sql`
and the CSV reports in `reports/`.

- **Scale:** 815 completed orders produced **$384,803 revenue** and
  **$150,281 profit** (39.1% overall margin) over 23 months.
- **Growth with seasonality:** monthly revenue roughly doubled from
  $13,795 in Jan 2025 to $27,970 in Nov 2026, with a clear holiday lift
  (Nov–Dec 2025 were the strongest months of that year). Cumulative revenue
  (Q2) makes the steady growth easy to present to stakeholders.
- **Categories are balanced, margins are not:** Electronics ($120,542),
  Home ($119,863), and Office ($118,173) each contribute about 31% of
  revenue, while Fitness is small ($26,224, 6.8%) but has by far the best
  margin at **51.3%** — a candidate for targeted promotion.
- **Big-ticket items drive revenue:** the top products are the Standing Desk
  ($66,566), Robot Vacuum ($59,252), and 27" Monitor ($38,871). Revenue
  concentration in a few high-price items is a risk worth monitoring.
- **SMB is the strongest segment:** SMB customers generated $184,796
  (48% of revenue) with the highest average revenue per customer ($3,360),
  ahead of Consumer ($3,135) and Enterprise ($2,914).
- **Online dominates:** Online orders are 496 of 815 completed orders and
  $232,691 (60%) of revenue, but also have the highest problem rate
  (8.1% cancelled/returned vs 5.8% for Partner) — worth investigating
  checkout and delivery experience.
- **Retention looks strong in this dataset:** 119 of 120 customers placed
  more than one completed order, so the RFM-style segmentation (Q7) focuses
  on identifying Champions and Big Spenders rather than churn rescue.

## What I learned

- Defining revenue once in a view (`vw_order_revenue`) keeps every report
  consistent and makes the "Completed orders only" rule impossible to forget.
- Window functions (`LAG`, running `SUM`, `RANK`, `NTILE`) answer trend,
  cumulative, ranking, and segmentation questions without self-joins.
- Reconciliation tests (monthly = category = customer revenue) catch
  modelling mistakes early.
