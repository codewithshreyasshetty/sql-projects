# 10 — Data Quality & ETL Reconciliation

**Level:** Advanced

A staging-to-clean ETL pipeline in pure SQL: a deliberately dirty staging
table (duplicates, nulls, invalid amounts/dates, orphan customer keys) is
validated into a clean target, every rejected row is quarantined with
exactly one reason, and source-vs-target reconciliation proves that
**clean + quarantined = source** — by row count and by amount, per run
and overall. Tests enforce the invariant.

**Skills practised:** data-quality checks (completeness, uniqueness,
validity, referential integrity) · deduplication with `ROW_NUMBER` ·
quarantine/reason-code design · reconciliation · ETL run trend analysis ·
idempotent transforms · CTEs and window functions · reporting views

## Business questions

1. Overall data-quality scorecard: which checks fail, and how badly?
2. Why were rows quarantined (one reason per rejected row, ranked)?
3. Source-vs-target reconciliation per run: do counts and amounts tie out?
4. ETL run trend: is source quality improving or degrading?
5. Completeness profile: what share of each staging column is missing?
6. Duplicate order ids: how many keys, how many extra rows, across runs?
7. Orphan customer keys: who keeps arriving, and how much value is stuck?
8. What does the clean target contain (revenue by month and status)?
9. Clean data by customer segment — proof the target is analysis-ready.
10. Quarantine reasons by run: which defect is growing fastest?

## Dataset

Synthetic data only (deterministic generator, fixed seed — no real
orders). Six monthly ETL runs (Jul–Dec 2026) land **2,655 rows** in
`staging_orders` against a 200-customer dimension. Staging is all-text
and unconstrained, like a raw source extract. Defects are injected at
rates that **grow run over run**: duplicate order ids (including replays
from earlier runs), missing order/customer ids, orphan customer keys,
invalid dates (`2026-13-45`, `2026-02-30`, `31/12/2026`), invalid
amounts (`-49.99`, `0`, `N/A`, `1,299.00`), and unknown statuses.

## How the transform works

`sql/05_transform.sql` classifies every staging row exactly once, in this
precedence order (first failed check wins the reason code):

`missing_order_id` → `invalid_order_id` → `duplicate_order_id`
(`ROW_NUMBER` over the key, first occurrence kept) →
`missing_customer_id` → `orphan_customer_id` → `invalid_order_date`
(`date(x) = x`, which also catches rollover dates like `2026-02-30`) →
`invalid_amount` (numeric pattern, single decimal point, > 0) →
`invalid_status`. Rows passing everything land in `orders_clean` with
proper types; the rest land in `quarantine_orders`. The transform is
idempotent (it clears both targets first), and missing
date/amount/status values surface as the corresponding `invalid_*`
reason rather than a separate `missing_*` code.

## Project structure

```text
sql/
  01_schema.sql            customers, etl_runs, staging_orders,
                           orders_clean, quarantine_orders
  02_seed_data.sql         Generated INSERT statements (dirty staging data)
  03_analysis_queries.sql  10 business questions answered in SQL
  04_reporting_views.sql   vw_data_quality_checks, vw_quarantine_summary,
                           vw_reconciliation, vw_etl_run_trend
  05_transform.sql         Staging -> clean + quarantine classification
scripts/
  generate_seed_data.py    Regenerates the seed data (fixed random seed)
  build_database.py        Runs schema -> seed -> transform -> views,
                           exports reports/*.csv, prints KPIs
reports/                   CSV exports of the reporting views
tests/                     9 tests, incl. clean + quarantined = source
```

## How to run

Requires Python 3 (standard library only — SQLite is built in).

```bash
python3 scripts/build_database.py         # builds etl.db + reports/*.csv + KPI JSON
python3 -m unittest discover -s tests -v  # run the tests (9 tests)
```

Then open `etl.db` in any SQLite browser. Note the build runs
`05_transform.sql` before `04_reporting_views.sql`, because the views
report on the transform's output.

## Key results (measured by running the build)

- **Reconciliation is exact:** 2,655 staging rows = **2,406 clean +
  249 quarantined** (9.38% quarantine rate). Per-run row difference and
  parseable-amount difference are **0 in all 6 runs** — no row is lost,
  double-counted or invented, and every staging id appears in exactly
  one target (all enforced by tests).
- **Why rows were rejected:** duplicate order id **76**, orphan customer
  **46**, invalid order date **44**, invalid amount **43**, invalid
  status **24**, missing customer id **8**, missing order id **8**.
  Duplicates are the single biggest defect (30.5% of quarantine).
- **Quality is degrading fast:** quarantine rate by run climbs
  **4.85% → 5.26% → 5.42% → 8.76% → 12.29% → 17.02%** (Jul–Dec 2026).
  At the December rate, roughly 1 in 6 source rows is unusable — the
  trend view exists to catch exactly this before it becomes an incident.
- **Independent check scorecard** (one bad row can fail several checks):
  uniqueness fails on 76 extra duplicate rows (2.86% of staging),
  referential integrity on 46 rows (1.73%), date validity on 44 (1.66%),
  amount validity on 43 (1.62%), status validity on 24 (0.90%).
  Completeness is comparatively good: worst column is order_date/status
  at 0.49% missing.
- **Duplicates are mostly replays:** 74 order ids are duplicated,
  creating 76 extra rows; **59 of the 74 keys appear in more than one
  run** (max 3 occurrences of one key) — the source is re-sending
  already-loaded orders, which points at an upstream watermark/idempotency
  bug rather than double entry.
- **Clean target is analysis-ready:** 2,406 validated orders with
  **$175,212.53 completed revenue**; by segment, Consumer $110,065.01
  (1,553 orders), SMB $47,890.06 (624), Enterprise $17,257.46 (229) —
  zero orphan keys, zero duplicate keys, all amounts > 0, all dates real.

## Limitations

- Synthetic defects at invented, deliberately worsening rates; the
  December spike is a designed trend, not an observed incident.
- One reason code per row (first failure wins) keeps reconciliation
  exact but hides secondary defects in the same row — the independent
  check scorecard (Q1) is the compensating view.
- Amount reconciliation covers parseable numeric amounts; non-numeric
  amounts (`N/A`) are excluded from all three sums equally, so they
  cannot break the tie-out but also carry no reconciled value.
- No late-arriving-dimension handling: orphan customers are quarantined,
  not held for a later customer load.

## What I learned

- Reconciliation is a design property, not a report: exhaustive,
  mutually exclusive classification makes `clean + quarantined = source`
  true by construction, and then a test just guards it.
- SQLite's `date('2026-02-30')` silently rolls over to March — validity
  needs `date(x) = x`, not just `date(x) IS NOT NULL`.
- Reason-code precedence is a business decision: deduplicating before
  other validations means a replayed row is reported as a duplicate even
  if it also has a bad amount.
