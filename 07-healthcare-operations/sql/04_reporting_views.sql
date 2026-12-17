-- Reporting views for healthcare operations.
-- No-show rate is defined over appointments that were not cancelled:
-- no-shows / (completed + no-shows). Cancelled slots can be rebooked,
-- no-show slots cannot, so they are the operational loss.

DROP VIEW IF EXISTS vw_monthly_ops;
DROP VIEW IF EXISTS vw_doctor_workload;
DROP VIEW IF EXISTS vw_department_ops;
DROP VIEW IF EXISTS vw_appointment_enriched;

-- One row per appointment with derived lead time, bands and calendar parts.
CREATE VIEW vw_appointment_enriched AS
SELECT
    a.*,
    CAST(julianday(date(a.appointment_ts)) - julianday(a.booked_date) AS INTEGER)
        AS lead_days,
    CASE
        WHEN julianday(date(a.appointment_ts)) - julianday(a.booked_date) <= 1 THEN '0-1 days'
        WHEN julianday(date(a.appointment_ts)) - julianday(a.booked_date) <= 7 THEN '2-7 days'
        WHEN julianday(date(a.appointment_ts)) - julianday(a.booked_date) <= 14 THEN '8-14 days'
        ELSE '15+ days'
    END AS lead_time_band,
    strftime('%Y-%m', a.appointment_ts) AS appointment_month,
    CAST(strftime('%w', a.appointment_ts) AS INTEGER) AS weekday_num,  -- 0=Sun
    CASE CAST(strftime('%w', a.appointment_ts) AS INTEGER)
        WHEN 0 THEN 'Sunday' WHEN 1 THEN 'Monday' WHEN 2 THEN 'Tuesday'
        WHEN 3 THEN 'Wednesday' WHEN 4 THEN 'Thursday' WHEN 5 THEN 'Friday'
        ELSE 'Saturday' END AS weekday_name,
    CAST(strftime('%H', a.appointment_ts) AS INTEGER) AS appointment_hour,
    CASE WHEN a.status = 'NoShow' THEN 1 ELSE 0 END AS is_no_show,
    CASE WHEN a.status = 'Completed' THEN 1 ELSE 0 END AS is_completed
FROM appointments a;

-- Department operations summary.
CREATE VIEW vw_department_ops AS
SELECT
    department,
    COUNT(*) AS appointments,
    SUM(is_completed) AS completed,
    SUM(is_no_show) AS no_shows,
    SUM(CASE WHEN status = 'Cancelled' THEN 1 ELSE 0 END) AS cancelled,
    ROUND(100.0 * SUM(is_no_show)
          / NULLIF(SUM(is_completed) + SUM(is_no_show), 0), 1) AS no_show_rate_pct,
    ROUND(AVG(wait_minutes), 1) AS avg_wait_minutes,
    ROUND(AVG(lead_days), 1) AS avg_lead_days
FROM vw_appointment_enriched
GROUP BY department;

-- Doctor workload and slot utilisation: the share of booked slots
-- that ended in a completed visit (the rest were no-shows/cancels).
CREATE VIEW vw_doctor_workload AS
SELECT
    d.doctor_id,
    d.doctor_name,
    d.department,
    COUNT(*) AS appointments,
    SUM(a.is_completed) AS completed,
    SUM(a.is_no_show) AS no_shows,
    ROUND(100.0 * SUM(a.is_no_show)
          / NULLIF(SUM(a.is_completed) + SUM(a.is_no_show), 0), 1) AS no_show_rate_pct,
    ROUND(AVG(a.wait_minutes), 1) AS avg_wait_minutes,
    COUNT(DISTINCT date(a.appointment_ts)) AS clinic_days,
    ROUND(100.0 * SUM(a.is_completed) / COUNT(*), 1) AS slot_utilisation_pct,
    ROUND(1.0 * COUNT(*) / COUNT(DISTINCT date(a.appointment_ts)), 2)
        AS appointments_per_clinic_day
FROM vw_appointment_enriched a
JOIN doctors d ON d.doctor_id = a.doctor_id
GROUP BY d.doctor_id, d.doctor_name, d.department;

-- Monthly operations trend.
CREATE VIEW vw_monthly_ops AS
SELECT
    appointment_month,
    COUNT(*) AS appointments,
    SUM(is_completed) AS completed,
    SUM(is_no_show) AS no_shows,
    ROUND(100.0 * SUM(is_no_show)
          / NULLIF(SUM(is_completed) + SUM(is_no_show), 0), 1) AS no_show_rate_pct,
    ROUND(AVG(wait_minutes), 1) AS avg_wait_minutes
FROM vw_appointment_enriched
GROUP BY appointment_month;
