-- Analysis queries: healthcare operations.
-- Run 01_schema.sql, 02_seed_data.sql and 04_reporting_views.sql first.
-- No-show rate = no-shows / (completed + no-shows), cancelled excluded.

-- Q1. What is the overall operational picture for 2024?
--     (conditional aggregation)
SELECT
    COUNT(*) AS appointments,
    SUM(is_completed) AS completed,
    SUM(is_no_show) AS no_shows,
    SUM(CASE WHEN status = 'Cancelled' THEN 1 ELSE 0 END) AS cancelled,
    ROUND(100.0 * SUM(is_no_show)
          / (SUM(is_completed) + SUM(is_no_show)), 1) AS no_show_rate_pct,
    ROUND(AVG(wait_minutes), 1) AS avg_wait_minutes,
    COUNT(DISTINCT patient_id) AS distinct_patients
FROM vw_appointment_enriched;

-- Q2. Which departments have the worst no-show problem and longest waits?
--     (segmentation, RANK)
SELECT
    department,
    appointments,
    completed,
    no_show_rate_pct,
    RANK() OVER (ORDER BY no_show_rate_pct DESC) AS no_show_rank,
    avg_wait_minutes,
    avg_lead_days
FROM vw_department_ops
ORDER BY no_show_rate_pct DESC;

-- Q3. Does booking further ahead cause more no-shows?
--     (lead-time band segmentation)
SELECT
    lead_time_band,
    COUNT(*) AS appointments,
    SUM(is_no_show) AS no_shows,
    ROUND(100.0 * SUM(is_no_show)
          / NULLIF(SUM(is_completed) + SUM(is_no_show), 0), 1) AS no_show_rate_pct,
    ROUND(AVG(lead_days), 1) AS avg_lead_days
FROM vw_appointment_enriched
GROUP BY lead_time_band
ORDER BY MIN(lead_days);

-- Q4. What are the median (p50) and p90 wait times by department?
--     Averages hide the tail; percentiles show the bad days.
--     (ROW_NUMBER window function to build percentiles in SQLite)
WITH ranked AS (
    SELECT
        department,
        wait_minutes,
        ROW_NUMBER() OVER (PARTITION BY department ORDER BY wait_minutes) AS rn,
        COUNT(*) OVER (PARTITION BY department) AS n
    FROM vw_appointment_enriched
    WHERE wait_minutes IS NOT NULL
)
SELECT
    department,
    n AS completed_visits,
    MAX(CASE WHEN rn = CAST(n * 0.5 AS INTEGER) + 1 THEN wait_minutes END) AS p50_wait_minutes,
    MAX(CASE WHEN rn = CAST(n * 0.9 AS INTEGER) + 1 THEN wait_minutes END) AS p90_wait_minutes,
    MAX(wait_minutes) AS max_wait_minutes
FROM ranked
GROUP BY department, n
ORDER BY p90_wait_minutes DESC;

-- Q5. Which doctors carry the heaviest workload, ranked within department?
--     (join view, RANK partitioned by department)
SELECT
    department,
    doctor_name,
    appointments,
    completed,
    no_show_rate_pct,
    avg_wait_minutes,
    slot_utilisation_pct,
    appointments_per_clinic_day,
    RANK() OVER (PARTITION BY department ORDER BY completed DESC) AS workload_rank_in_dept
FROM vw_doctor_workload
ORDER BY completed DESC
LIMIT 15;

-- Q6. How are volume, no-shows and waits trending month to month?
--     (time analysis, LAG)
SELECT
    appointment_month,
    appointments,
    completed,
    no_show_rate_pct,
    ROUND(no_show_rate_pct - LAG(no_show_rate_pct) OVER (ORDER BY appointment_month), 1)
        AS no_show_rate_change_pp,
    avg_wait_minutes
FROM vw_monthly_ops
ORDER BY appointment_month;

-- Q7. Which weekdays are the peak load, and do Mondays no-show more?
--     (calendar segmentation)
SELECT
    weekday_name,
    COUNT(*) AS appointments,
    ROUND(100.0 * SUM(is_no_show)
          / NULLIF(SUM(is_completed) + SUM(is_no_show), 0), 1) AS no_show_rate_pct,
    ROUND(AVG(wait_minutes), 1) AS avg_wait_minutes
FROM vw_appointment_enriched
GROUP BY weekday_num, weekday_name
ORDER BY weekday_num;

-- Q8. At which hours do waits blow out? (hourly time analysis)
SELECT
    appointment_hour,
    COUNT(*) AS appointments,
    SUM(is_completed) AS completed,
    ROUND(AVG(wait_minutes), 1) AS avg_wait_minutes
FROM vw_appointment_enriched
GROUP BY appointment_hour
ORDER BY appointment_hour;

-- Q9. How concentrated is demand in repeat patients?
--     (patient segmentation with a CTE, cumulative share)
WITH per_patient AS (
    SELECT patient_id, COUNT(*) AS visits,
           SUM(is_completed) AS completed_visits
    FROM vw_appointment_enriched
    GROUP BY patient_id
),
segmented AS (
    SELECT
        CASE WHEN visits = 1 THEN '1 visit'
             WHEN visits BETWEEN 2 AND 3 THEN '2-3 visits'
             WHEN visits BETWEEN 4 AND 6 THEN '4-6 visits'
             ELSE '7+ visits' END AS patient_segment,
        COUNT(*) AS patients,
        SUM(visits) AS appointments
    FROM per_patient
    GROUP BY patient_segment
)
SELECT
    patient_segment,
    patients,
    appointments,
    ROUND(100.0 * appointments / SUM(appointments) OVER (), 1) AS appointment_share_pct
FROM segmented
ORDER BY CASE patient_segment
    WHEN '1 visit' THEN 1 WHEN '2-3 visits' THEN 2
    WHEN '4-6 visits' THEN 3 ELSE 4 END;

-- Q10. Do new patients and online bookings no-show more than follow-ups
--      and phone bookings? (two-dimensional segmentation)
SELECT
    visit_type,
    booking_channel,
    COUNT(*) AS appointments,
    ROUND(100.0 * SUM(is_no_show)
          / NULLIF(SUM(is_completed) + SUM(is_no_show), 0), 1) AS no_show_rate_pct
FROM vw_appointment_enriched
GROUP BY visit_type, booking_channel
ORDER BY no_show_rate_pct DESC;
