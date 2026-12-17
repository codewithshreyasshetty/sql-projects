# 06 — Banking Transactions & Fraud Signals (SQL)

**Level:** Intermediate–Advanced

Can a transparent, rule-based SQL score catch injected fraud patterns —
velocity bursts, unusual amounts, night-time activity, new cities — and
how well does it actually perform? This project builds the rule as a SQL
view, then measures its **precision and recall** against ground-truth
labels, exactly how a fraud team would evaluate a first-line rule before
reaching for ML.

**Skills practised:** joins · CTEs · window functions (per-account
averages) · correlated subqueries (velocity) · conditional aggregation ·
confusion matrix / precision / recall in SQL · threshold sweep ·
segmentation and ranking

> ⚠️ **Synthetic data with injected patterns.** Every account and
> transaction is generated (fixed seed). A small fraud set was deliberately
> injected with recognisable patterns and labelled `is_fraud = 1`. The
> scoring rule never reads that label; the label exists only so the rule
> can be scored. Performance numbers below are therefore optimistic
> compared with real-world fraud and must not be quoted as real results.

## Business questions

1. How big is fraud by count, rate and value — and on which channels/categories?
2. Which behavioural signals (velocity, night, new city, amount vs account
   average, high-risk category) actually separate fraud from legitimate use?
3. How precise is a points-based flagging rule, and how much fraud does it catch?
4. What does each flagging threshold trade off (precision vs recall)?
5. Which accounts should investigators review first?

## Dataset

- 250 synthetic accounts (Retail / Premium / SME; Savings / Current; 8 home cities)
- 8,579 transactions, Jan–Jun 2024, across UPI, Card, POS, ATM, NetBanking
- 186 labelled fraud transactions (2.17%) on 55 accounts, injected as
  rapid-fire bursts and singletons combining: 2+ transactions in the prior
  60 minutes, 00:00–04:59 timing, amounts several times the account norm,
  a city different from the account's home city, and high-risk merchant
  categories (Electronics, Gift Cards, Crypto, Jewellery, Travel)

## The rule (`vw_txn_scored`)

| Signal | Points |
|--------|--------|
| Amount ≥ 3× account average (≥ 2×) | 2 (1) |
| Velocity: 2+ earlier transactions in prior 60 minutes | 2 |
| Night-time (00:00–04:59) | 1 |
| City ≠ account home city | 1 |
| High-risk merchant category | 1 |

Flagged for review at **score ≥ 3**.

## Project structure

```text
sql/
  01_schema.sql            accounts + transactions, constraints, indexes
  02_seed_data.sql         generated INSERTs (synthetic, injected fraud)
  03_analysis_queries.sql  10 numbered business questions
  04_reporting_views.sql   scored transactions, rule performance, risk views
scripts/
  build_database.py        builds banking.db, exports reports/*.csv, prints KPI JSON
reports/                   fraud_rule_performance, channel_fraud,
                           account_risk, flagged_transactions (CSV)
tests/test_queries.py      7 unittest tests (confusion-matrix reconciliation etc.)
```

## How to run

Requires Python 3 (standard library only — SQLite is built in).

```bash
python3 scripts/build_database.py          # builds banking.db + reports/*.csv + KPI JSON
python3 -m unittest discover -s tests -v   # run the tests
```

## Reporting views

| View | Purpose |
|------|---------|
| `vw_txn_scored` | Every transaction with behavioural features, risk score and flag (label not used) |
| `vw_fraud_rule_performance` | TP/FP/FN/TN plus precision and recall vs the labels |
| `vw_channel_fraud` | Fraud count, rate and value per channel |
| `vw_account_risk` | Per-account fraud/flagged totals for investigation queues |

## Results (measured by running the build)

All figures are the actual output on the seed data.

- **Scale:** 186 fraud transactions of 8,579 (**2.17%**) but
  **₹4,503,259.68** of ₹44,906,520.18 total value (**10.03%**) — fraud
  amounts are far larger than legitimate ones (e.g. Retail average
  ₹8,211.65 fraud vs ₹1,872.81 legitimate; SME ₹97,373.29 vs ₹18,372.47).
- **Rule performance at score ≥ 3:** 256 flagged → 167 true positives,
  89 false positives, 19 missed frauds. **Precision 65.2%, recall 89.8%.**
- **Threshold sweep (Q10):** ≥2 catches 98.9% of fraud at 27.5% precision
  (668 alerts); ≥4 gives 97.1% precision but only 72.6% recall. The ≥3
  cut-off is the balanced operating point for a review queue.
- **Strongest signals (Q6):** velocity is the cleanest separator in this
  injected data (88 transactions with 2+ prior in 60 minutes, all 88
  labelled fraud — an artefact of how bursts were injected), followed by
  night-time (44.24% fraud rate), amount ≥3× account average (28.53%)
  and new city (19.83%), vs a 2.17% base rate.
- **Channels:** NetBanking has the highest fraud rate (**5.99%**, 37/618),
  then Card 4.39% (97/2,208, and the largest fraud value,
  ₹2,539,388.16), UPI 1.36%; no fraud was injected on ATM/POS.
- **Categories:** Crypto 34.95% fraud rate, Travel 17.07%, Jewellery
  11.71%, Electronics 8.56%, Gift Cards 5.69%; everyday categories
  (Groceries, Utilities, Fuel…) are at 0% in this synthetic set.
- **Riskiest account:** account 174 (SME, Hyderabad) with 6 fraud
  transactions worth ₹607,439.93 and 7 flagged transactions — the top of
  the `vw_account_risk` investigation queue.

## Limitations

- Fraud patterns were injected to be findable; real fraud adapts, labels
  arrive late and incomplete, and legitimate behaviour (travel, festivals,
  salary day) creates far more false positives. Treat precision/recall
  here as a demonstration of method, not expected production performance.
- The account average includes the fraud transactions themselves, which
  dilutes the amount-ratio signal for heavily hit accounts; a median or a
  trailing baseline would be stronger.
- ATM/POS carry no injected fraud, so channel comparisons are bounded by
  the simulation design.
