# 07 — Healthcare Operations: No-Shows, Waits & Workload (SQL)

**Level:** Intermediate

Why do patients not show up, where do waits blow out, and which doctors
carry the heaviest load? Ten SQL queries analyse a synthetic year of
hospital appointments, with reporting views for department operations,
doctor workload and monthly trends.

**Skills practised:** joins · CTEs · window functions (`RANK`,
`ROW_NUMBER` percentiles, `LAG`) · CASE segmentation (lead-time bands) ·
calendar/time analysis (weekday, hour, month) · repeat-patient
segmentation · conditional aggregation

**Definitions:** no-show rate = no-shows ÷ (completed + no-shows).
Cancelled appointments are excluded — a cancelled slot can be rebooked,
a no-show slot is simply lost. Wait time is recorded only for completed
visits.

## Business questions

1. Which departments have the worst no-show rate and longest waits?
2. Does booking further ahead increase no-shows (lead-time bands)?
3. What are the median (p50) and p90 waits — not just the average?
4. Which doctors carry the most completed visits, ranked within department,
   and how well are their booked slots utilised?
5. When is peak load (weekday/hour), and how is demand concentrated in
   repeat patients?

## Dataset

Deterministic **synthetic** data (fixed seed; no real patients), calendar
year 2024:

- 900 patients, 30 doctors (5 each in General Medicine, Cardiology,
  Orthopedics, Pediatrics, Dermatology, Neurology)
- 6,000 appointments with booked date, appointment timestamp, status
  (Completed / NoShow / Cancelled), visit type, booking channel,
  wait minutes and scheduled duration
- No-show probability was generated to rise with booking lead time and to
  vary by department; waits vary by department and peak hours

## Project structure

```text
sql/
  01_schema.sql            doctors, patients, appointments + constraints
  02_seed_data.sql         generated INSERTs (6,000 appointments)
  03_analysis_queries.sql  10 numbered business questions
  04_reporting_views.sql   4 reporting views
scripts/
  build_database.py        builds healthcare.db, exports reports/*.csv, prints KPI JSON
reports/                   department_ops, doctor_workload, monthly_ops,
                           lead_time_no_show (CSV)
tests/test_queries.py      7 unittest tests (reconciliation + all queries run)
```

## How to run

Requires Python 3 (standard library only — SQLite is built in).

```bash
python3 scripts/build_database.py          # builds healthcare.db + reports/*.csv + KPI JSON
python3 -m unittest discover -s tests -v   # run the tests
```

## Reporting views

| View | Purpose |
|------|---------|
| `vw_appointment_enriched` | Lead days/band, month, weekday, hour, no-show/completed flags |
| `vw_department_ops` | Volume, no-show rate, average wait and lead time per department |
| `vw_doctor_workload` | Completed visits, no-show rate, wait, slot utilisation per doctor |
| `vw_monthly_ops` | Monthly volume, no-show rate and average wait |

## Results (measured by running the build)

All figures are the actual output on the seed data.

- **Overall:** 6,000 appointments → 4,582 completed, **984 no-shows**,
  434 cancelled. Overall no-show rate **17.7%**; average wait
  **27.0 minutes**; 877 distinct patients seen.
- **By department:** Dermatology has the worst no-show rate (**22.8%**),
  then Pediatrics 20.9% and General Medicine 19.1%; Neurology is lowest
  (12.0%) but has the longest waits (avg **34.1 min**, p50 34, **p90 48**).
  Dermatology is the mirror image — shortest waits (avg 18.3, p90 31)
  yet the most no-shows, so its problem is booking behaviour, not queues.
- **Lead time is the clearest lever:** no-show rate rises monotonically
  with how far ahead the appointment was booked — **11.6%** at 0–1 days,
  18.4% at 2–7 days, 23.0% at 8–14 days, **25.6%** at 15+ days.
  Reminders/confirmation for long-lead bookings, or shorter booking
  windows, target exactly this gradient.
- **Wait percentiles (Q4):** p90 waits run 13–17 minutes above the median
  in every department (e.g. General Medicine p50 30 → p90 44), so
  staffing to the average under-serves the busiest decile.
- **Peak load:** Monday is the busiest weekday (1,123 appointments) and
  has the highest weekday no-show rate (19.8%); waits peak at 10:00–11:00
  (avg 33.6 and 33.5 minutes vs 23.9 at 08:00).
- **Doctor workload:** General Medicine doctors carry the most completed
  visits (top: 270 completed, 74.4% slot utilisation); the best slot
  utilisation in the top 15 is a Cardiology doctor at 84.9% with a 9.4%
  no-show rate — workload rank and slot utilisation tell different stories.
- **Repeat patients:** 289 patients with 7+ visits (of 877 seen) account
  for **66.0%** of all appointments — demand is concentrated in a chronic/
  follow-up cohort, which is where continuity scheduling matters most.
- **Booking channel:** new patients booking online no-show most (20.4%);
  walk-ins least (8.6–11.0%), consistent with the lead-time effect.
- **Monthly trend:** no-show rate ranges 15.9% (Mar) to 20.0% (May–Jun)
  with no sustained drift; average wait stays in a 25.8–27.8 minute band.

## Limitations

- Synthetic data with planted patterns (especially the lead-time gradient);
  effect sizes are illustrative, not clinical benchmarks.
- Slot utilisation is completed ÷ booked appointments; the data has no
  roster/shift capacity, so true capacity utilisation cannot be computed.
- Wait time is a single recorded value per completed visit — no
  check-in/rooming/doctor-start timestamps to split the wait into stages.
