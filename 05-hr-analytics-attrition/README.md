# 05 — HR Analytics & Attrition (SQL)

**Level:** Intermediate

Where is attrition concentrated — by department, tenure, pay band,
performance and manager — and how has headcount moved over time? Ten SQL
queries answer those questions over a synthetic employee dataset, with
reusable reporting views and CSV exports.

**Skills practised:** joins (including a manager self-join) · CTEs ·
window functions (`RANK`, `NTILE`, `LAG`, rolling frames) · recursive
CTEs (month spine) · CASE segmentation · cohort analysis · conditional
aggregation

## Business questions

1. What is overall attrition, and which departments lose the most people?
2. At what tenure do people leave — early-tenure churn or long-service loss?
3. Do lower-paid employees leave more (salary quartiles via `NTILE`)?
4. How does performance rating relate to attrition (regretted loss)?
5. Which managers have the widest span of control, and what is their team attrition?
6. How has headcount trended month by month, and are exits accelerating?
7. Which hire cohorts retained best, and does location matter?

## Dataset

Deterministic **synthetic** data (fixed seed; no real people), snapshot
date **2024-12-31**:

- 600 employees hired 2018–2024 across 6 departments (Engineering, Sales,
  Support, Marketing, Finance, Operations), 5 locations, with job role,
  manager (self-referencing), annual salary (INR) and a 1–5 performance rating
- 85 leavers (`exit_date` set), 515 active at the snapshot
- Attrition was generated to vary by department, performance and relative
  pay, so the queries have genuine patterns to surface

## Project structure

```text
sql/
  01_schema.sql            employees table, constraints, indexes
  02_seed_data.sql         generated INSERTs (600 employees)
  03_analysis_queries.sql  10 numbered business questions
  04_reporting_views.sql   4 reporting views
scripts/
  build_database.py        builds hr.db, exports reports/*.csv, prints KPI JSON
reports/                   department_attrition, monthly_headcount,
                           manager_span, employee_enriched (CSV)
tests/test_queries.py      7 unittest tests (reconciliation + all queries run)
```

## How to run

Requires Python 3 (standard library only — SQLite is built in).

```bash
python3 scripts/build_database.py          # builds hr.db + reports/*.csv + KPI JSON
python3 -m unittest discover -s tests -v   # run the tests
```

Then open `hr.db` in any SQLite browser, or run the queries in
`sql/03_analysis_queries.sql` directly (run schema, seed and views first).

## Reporting views

| View | Purpose |
|------|---------|
| `vw_employee_enriched` | One row per employee: leaver flag, tenure years/band, hire year |
| `vw_department_attrition` | Employees, leavers, attrition %, pay and performance per department |
| `vw_monthly_headcount` | Monthly hires/exits/net/closing headcount, 2018-01–2024-12 (recursive month spine) |
| `vw_manager_span` | Span of control and team attrition per manager (self-join) |

## Results (measured by running the build)

All figures below are the actual output of `scripts/build_database.py`
and the queries in `sql/03_analysis_queries.sql` on the seed data.

- **Overall:** 85 of 600 employees left — **14.2% attrition**; 515 active
  at 2024-12-31. Average leaver tenure is **1.4 years** vs 3.76 years for
  active employees, so exits are heavily early-tenure.
- **By department:** Sales is highest at **22.5%** (25/111), then Support
  **19.8%** (19/96) and Operations 14.4%; Finance is lowest at **3.6%**
  (2/56), with Marketing 9.6% and Engineering 10.8%. The two
  customer-facing teams are the retention problem.
- **By tenure band:** 45 of the 85 leavers left within their first year
  (49.5% of everyone whose observed tenure is <1 year), vs 20.6% at
  1–2 years, 8.6% at 2–4 years and 2.1% at 4+ years. Onboarding and the
  first-year experience are where intervention pays.
- **Performance:** attrition falls as rating rises — 21.4% (rating 1) and
  22.4% (rating 2), 15.3% (3), 12.2% (4), and only **4.2%** for top-rated
  (5) employees. Regretted loss exists (26 leavers rated 4–5) but is not
  the dominant pattern.
- **Salary quartiles (`NTILE(4)`):** attrition is *not* monotonic in pay —
  Q1 15.3%, Q2 **20.7%** (highest), Q3 8.7%, Q4 12.0%. Company-wide
  quartiles mix departments (Q2 is heavy in Sales/Support roles), a good
  reminder to segment pay within department before concluding "pay more".
- **Location:** Hyderabad highest (19.5%), Pune lowest (9.4%); Remote sits
  mid-pack at 16.0%.
- **Managers:** widest span is **11 active reports** (two Engineering
  managers); team attrition among the widest spans ranges 0–25%, so span
  alone does not explain exits in this data.
- **Headcount:** grew steadily to 515 by Dec 2024; rolling 12-month net
  change was +35 at Dec 2024. Quarterly exits show no sustained
  acceleration (3 in 2024-Q4).

## Limitations

- Synthetic data with deliberately planted patterns; rates are illustrative,
  not benchmarks.
- Tenure-band attrition uses observed tenure at exit/snapshot, so it shows
  where exits concentrate rather than a true hazard/survival rate.
- Salary is a single current figure (no pay history or increments), and
  performance is one rating, so cause-and-effect claims would need more data.
