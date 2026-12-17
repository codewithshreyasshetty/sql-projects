-- Reporting views for HR analytics. Snapshot date: 2024-12-31.
-- Run after 01_schema.sql and 02_seed_data.sql.

DROP VIEW IF EXISTS vw_manager_span;
DROP VIEW IF EXISTS vw_monthly_headcount;
DROP VIEW IF EXISTS vw_department_attrition;
DROP VIEW IF EXISTS vw_employee_enriched;

-- One row per employee with derived tenure / leaver flags / tenure band.
-- Tenure is observed tenure: hire to exit, or hire to snapshot if active.
CREATE VIEW vw_employee_enriched AS
SELECT
    e.*,
    CASE WHEN e.exit_date IS NULL THEN 0 ELSE 1 END AS is_leaver,
    ROUND((julianday(COALESCE(e.exit_date, '2024-12-31')) - julianday(e.hire_date)) / 365.25, 2)
        AS tenure_years,
    CASE
        WHEN (julianday(COALESCE(e.exit_date, '2024-12-31')) - julianday(e.hire_date)) < 365 THEN '<1 year'
        WHEN (julianday(COALESCE(e.exit_date, '2024-12-31')) - julianday(e.hire_date)) < 730 THEN '1-2 years'
        WHEN (julianday(COALESCE(e.exit_date, '2024-12-31')) - julianday(e.hire_date)) < 1461 THEN '2-4 years'
        ELSE '4+ years'
    END AS tenure_band,
    strftime('%Y', e.hire_date) AS hire_year
FROM employees e;

-- Attrition, pay and performance summarised per department.
CREATE VIEW vw_department_attrition AS
SELECT
    department,
    COUNT(*) AS employees,
    SUM(is_leaver) AS leavers,
    COUNT(*) - SUM(is_leaver) AS active_employees,
    ROUND(100.0 * SUM(is_leaver) / COUNT(*), 1) AS attrition_pct,
    ROUND(AVG(CASE WHEN is_leaver = 0 THEN annual_salary_inr END)) AS avg_active_salary_inr,
    ROUND(AVG(performance_rating), 2) AS avg_performance_rating,
    ROUND(AVG(CASE WHEN is_leaver = 1 THEN tenure_years END), 2) AS avg_leaver_tenure_years
FROM vw_employee_enriched
GROUP BY department;

-- Monthly hires, exits and closing headcount (recursive month spine so
-- months with no movement still appear).
CREATE VIEW vw_monthly_headcount AS
WITH RECURSIVE months(month) AS (
    SELECT '2018-01'
    UNION ALL
    SELECT strftime('%Y-%m', date(month || '-01', '+1 month'))
    FROM months WHERE month < '2024-12'
),
movement AS (
    SELECT
        m.month,
        (SELECT COUNT(*) FROM employees e
          WHERE strftime('%Y-%m', e.hire_date) = m.month) AS hires,
        (SELECT COUNT(*) FROM employees e
          WHERE strftime('%Y-%m', e.exit_date) = m.month) AS exits
    FROM months m
)
SELECT
    month,
    hires,
    exits,
    hires - exits AS net_change,
    SUM(hires - exits) OVER (ORDER BY month) AS closing_headcount
FROM movement;

-- Span of control per manager (self-join), with team attrition.
-- total_reports counts everyone who ever reported to the manager in the
-- data; active_reports is the span at the snapshot date.
CREATE VIEW vw_manager_span AS
SELECT
    m.employee_id AS manager_id,
    m.full_name AS manager_name,
    m.department,
    COUNT(r.employee_id) AS total_reports,
    SUM(CASE WHEN r.exit_date IS NULL THEN 1 ELSE 0 END) AS active_reports,
    ROUND(100.0 * SUM(CASE WHEN r.exit_date IS NOT NULL THEN 1 ELSE 0 END)
          / COUNT(r.employee_id), 1) AS team_attrition_pct,
    ROUND(AVG(r.annual_salary_inr)) AS avg_team_salary_inr,
    ROUND(AVG(r.performance_rating), 2) AS avg_team_performance
FROM employees m
JOIN employees r ON r.manager_id = m.employee_id
GROUP BY m.employee_id, m.full_name, m.department;
