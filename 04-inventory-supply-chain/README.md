# 04 — Inventory & Supply Chain Analysis

**Level:** Intermediate–Advanced

Inventory health analysis for a multi-warehouse retailer: which products
drive revenue (ABC), what is about to stock out, what is dead stock tying up
cash, how full is each warehouse, and which suppliers actually deliver on time?

**Skills practised:** ABC classification (cumulative window share) ·
days-of-cover · reorder alerts · dead/overstock analysis · warehouse
utilisation · supplier lead-time reliability · joins, CTEs, window functions

## Business questions

1. How concentrated is revenue across products (ABC classes), and how much
   stock value sits in each class? (Q1)
2. Which products stock out within two weeks at the current sales rate? (Q2, Q3)
3. How much cash is trapped in dead/slow stock and overstock? (Q4, Q10)
4. Which warehouses are full, which have room, and where are zero-stock
   lines concentrated? (Q5)
5. Which suppliers meet their promised lead times and fill orders fully? (Q6)
6. Which categories hold a disproportionate share of stock value vs revenue? (Q7)

## Dataset

Synthetic data generated deterministically (`scripts/generate_seed_data.py`,
fixed seed — no real company data), shaped like a warehouse-management extract:

- **60 products** in 5 categories, **4 warehouses**, **8 suppliers** with
  different promised lead times (10–28 days)
- **5,094 stock movements** (Sale / Restock / Return) covering Jan–Jun 2026
  (181 days) — this is the demand history behind sales velocity and
  days-of-cover. `quantity_change` is signed: sales negative, restocks positive
- **Inventory snapshot as of 2026-06-30**: 240 product × warehouse lines with
  quantity on hand and reorder point, mixing healthy cover, near-stockout
  lines, overstock and dead stock
- **160 purchase orders** with expected vs received dates and quantities, so
  actual lead time, on-time % and fill rate can be measured; a few are still
  in transit (`received_date IS NULL`)
- Demand is Pareto-shaped: a few fast movers drive most sales, a long tail
  sells slowly, and some products barely sell at all

Definitions: **days of cover** = units on hand ÷ average daily units sold.
**ABC class** by cumulative share of sales revenue (A = first 70%, B = next
20%, C = rest). Stock value is at unit cost.

## Key results (measured by running the project)

| Metric | Value |
|---|---|
| Products / warehouses / suppliers | 60 / 4 / 8 |
| Units on hand (2026-06-30) | 5,693 |
| Stock value at cost | $351,642.01 |
| Units sold Jan–Jun 2026 | 13,739 ($1,317,278.95 revenue) |
| Reorder-alert lines (≤ reorder point) | 89 of 240 |
| Products with <14 days of cover | 14 |
| Dead/slow products (≤5 sold in 181 days) | 11, holding $137,184.16 of stock |
| Average warehouse utilisation | 70.8% |
| Supplier on-time rate | 66.9% |

Insights from the analysis queries:

- **Classic Pareto, inverted stock:** 13 A-class products (22% of range)
  generate 68.1% of revenue, while 34 C-class products generate just 10.4%
  of revenue but hold $154,952.29 — 44.1% of all stock value. Working
  capital is concentrated exactly where sales are not.
- **Dead stock is the single biggest problem:** 11 products sold ≤5 units in
  181 days yet hold $137,184.16 (39.0% of stock value). Worst offender:
  Picture Frame (SKU-0023) — 2 units sold, 148 on hand, $22,689.88 tied up.
  Clearance/markdown candidates, in value order, are Q4's output.
- **Stockout risk coexists with overstock:** 14 products have under 14 days
  of cover (8 under 7 days) and 59 reorder-alert lines will run out before
  the supplier lead time elapses, while 12 products carry >120 days of cover
  with $132,916.36 of excess above a 60-day target. This is a rebalancing
  problem, not a total-stock problem.
- **Warehouses are unevenly loaded:** North DC (Delhi) is 91.3% full while
  East DC (Kolkata) is 47.2% full and also has the most zero-stock lines
  (7) — stock is in the wrong places.
- **Supplier reliability varies widely:** Austin Supply Co delivers 100%
  on time (avg 6.1 days vs 10 promised); Jaipur Textiles manages 42.9%
  (avg 1.5 days late on a 12-day promise) and Shenzhen BrightTech 50.0% on
  the longest lead time (28 days promised, 29.0 actual). Unreliable, slow
  suppliers are where safety stock — or a supplier switch — is needed.
- **Category mismatch:** Electronics holds $112,837.26 of stock (32.1% of
  value) for 25.5% of revenue, while Fitness produces the most revenue
  ($451,863.67) on $66,766.50 of stock.

## Project structure

```text
sql/
  01_schema.sql            Suppliers, warehouses, products, inventory, movements, POs
  02_seed_data.sql         Generated INSERT statements for the dataset
  03_analysis_queries.sql  10 business questions answered in SQL
  04_reporting_views.sql   Demand, ABC/cover, utilisation, alerts, supplier views
scripts/
  generate_seed_data.py    Regenerates the seed data (fixed random seed)
  build_database.py        Builds inventory.db, exports reports/*.csv, prints KPI JSON
reports/                   CSV exports of the reporting views
tests/                     11 sanity tests (reconciliation, ABC, cover, alerts, lead times)
```

## How to run

Requires Python 3 (standard library only — SQLite is built in).

```bash
python3 scripts/build_database.py         # builds inventory.db + reports/*.csv, prints KPIs
python3 -m unittest discover -s tests -v  # run the sanity tests
```

Then open `inventory.db` in any SQLite browser, or run the queries in
`sql/03_analysis_queries.sql` directly. The SQL ports to PostgreSQL / MySQL
with minor date-function changes.

## Reporting views

| View | Purpose |
|------|---------|
| `vw_product_demand` | Units sold/returned, revenue, avg daily demand, last sale per product |
| `vw_product_inventory` | Stock position + days of cover + ABC class per product |
| `vw_warehouse_utilisation` | Units vs capacity, utilisation %, zero-stock lines per warehouse |
| `vw_reorder_alerts` | Lines at/below reorder point with cover and suggested order qty |
| `vw_supplier_performance` | Actual vs promised lead time, on-time %, fill rate per supplier |

## Limitations

- Synthetic data: demand tiers and supplier reliability are built into the
  generator, so findings demonstrate method, not a real business.
- The inventory snapshot is a point-in-time count and is not reconciled
  movement-by-movement against an opening balance.
- Days of cover assumes the Jan–Jun average sales rate continues (no
  seasonality or trend forecast), and reorder points are static rather than
  service-level based.
- Movements are weekly aggregates per product × warehouse, not individual
  transactions; no batch/expiry or in-transit stock allocation is modelled.
