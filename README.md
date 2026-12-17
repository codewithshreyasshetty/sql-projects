# SQL Projects

A collection of 10 SQL portfolio projects — all complete. Each project is
self-contained: schema, deterministic synthetic data, 10 analysis queries,
reporting views, CSV reports, tests, and a README explaining the business
insights behind the results. SQLite dialect; everything runs with Python's
standard library only (`python3 scripts/build_database.py` inside a project).

🌐 Live site: https://codewithshreyasshetty.github.io/sql-projects/

## Projects

| # | Project | Level | Skills practised | Status |
|---|---------|-------|------------------|--------|
| 01 | [SQL Data Analyst Portfolio Project](01-sql-data-analyst-portfolio/) | Intermediate | Time-based analysis, cumulative metrics, segmentation, joins, CTEs, window functions | ✅ Done |
| 02 | [Customer Cohort & Retention](02-customer-cohort-retention/) | Intermediate | Cohort retention matrix, LTV, churn-risk bands, NTILE deciles | ✅ Done |
| 03 | [Marketing Funnel & Campaign ROI](03-marketing-funnel-campaign-roi/) | Intermediate | Funnel conversion, CAC/ROAS, RANK per channel, drop-off analysis | ✅ Done |
| 04 | [Inventory & Supply Chain](04-inventory-supply-chain/) | Intermediate | ABC classification, days-of-cover, reorder alerts, supplier performance | ✅ Done |
| 05 | [HR Analytics & Attrition](05-hr-analytics-attrition/) | Intermediate | Attrition segmentation, recursive month spine, NTILE salary bands, self-joins | ✅ Done |
| 06 | [Banking Transactions & Fraud Signals](06-banking-transactions-fraud-signals/) | Advanced | Rule-based fraud flags, velocity checks, precision/recall, threshold sweep | ✅ Done |
| 07 | [Healthcare Operations](07-healthcare-operations/) | Intermediate | No-show analysis, wait-time percentiles, workload ranking, lead-time bands | ✅ Done |
| 08 | [Subscription SaaS Metrics](08-subscription-saas-metrics/) | Advanced | MRR bridge with LAG, churn, NRR/GRR, cohort retention, ARPA | ✅ Done |
| 09 | [Logistics Delivery Performance](09-logistics-delivery-performance/) | Intermediate | On-time %, lane/carrier scorecards, cost per kg, transit percentiles | ✅ Done |
| 10 | [Data Quality & ETL Reconciliation](10-data-quality-etl-reconciliation/) | Advanced | Dedup with ROW_NUMBER, quarantine reasons, source-to-target reconciliation | ✅ Done |

**78 tests pass across the series.** All datasets are synthetic and
deterministic; headline results are measured from the generated data and
documented in each project's README.
