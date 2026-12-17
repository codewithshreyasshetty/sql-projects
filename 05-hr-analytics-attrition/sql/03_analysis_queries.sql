-- Analysis queries: HR analytics & attrition.
-- Run 01_schema.sql, 02_seed_data.sql and 04_reporting_views.sql first.
-- Snapshot date is 2024-12-31 throughout. Each query answers one question.

-- Q1. What is the overall attrition picture at the snapshot date?
--     (conditional aggregation)
SELECT
    COUNT(*) AS employees_ever,
    SUM(is_leaver) AS leavers,
    COUNT(*) - SUM(is_leaver) AS active_employees,
    ROUND(100.0 * SUM(is_leaver) / COUNT(*), 1) AS overall_attrition_pct,
    ROUND(AVG(CASE WHEN is_leaver = 1 THEN tenure_years END), 2) AS avg_leaver_tenure_years,
    ROUND(AVG(CASE WHEN is_leaver = 0 THEN tenure_years END), 2) AS avg_active_tenure_years
FROM vw_employee_enriched;

-- Q2. Which departments lose the most people, and how do they rank?
--     (segmentation, RANK window function)
SELECT
    department,
    employees,
    leavers,
    attrition_pct,
    RANK() OVER (ORDER BY attrition_pct DESC) AS attrition_rank,
    avg_active_salary_inr,
    avg_leaver_tenure_years
FROM vw_department_attrition
ORDER BY attrition_pct DESC;

-- Q3. At what tenure do people leave? Attrition by observed tenure band.
--     Note: active employees sit in the band they have reached so far, so
--     this shows where exits concentrate rather than a hazard rate.
--     (CASE segmentation)
SELECT
    tenure_band,
    COUNT(*) AS employees,
    SUM(is_leaver) AS leavers,
    ROUND(100.0 * SUM(is_leaver) / COUNT(*), 1) AS attrition_pct
FROM vw_employee_enriched
GROUP BY tenure_band
ORDER BY MIN(tenure_years);

-- Q4. How has headcount moved month by month, and what is the rolling
--     12-month net change? (time analysis, window frames)
WITH rolling AS (
    SELECT
        month, hires, exits, net_change, closing_headcount,
        SUM(net_change) OVER (ORDER BY month ROWS BETWEEN 11 PRECEDING AND CURRENT ROW)
            AS net_change_12m
    FROM vw_monthly_headcount
)
SELECT * FROM rolling
WHERE month >= '2022-01'
ORDER BY month;

-- Q5. Do lower-paid employees leave more? Attrition by salary quartile.
--     Quartiles are company-wide, so this also reflects department mix.
--     (NTILE window function, CTE)
WITH banded AS (
    SELECT *, NTILE(4) OVER (ORDER BY annual_salary_inr) AS salary_quartile
    FROM vw_employee_enriched
)
SELECT
    salary_quartile,
    MIN(annual_salary_inr) AS min_salary_inr,
    MAX(annual_salary_inr) AS max_salary_inr,
    COUNT(*) AS employees,
    ROUND(100.0 * SUM(is_leaver) / COUNT(*), 1) AS attrition_pct
FROM banded
GROUP BY salary_quartile
ORDER BY salary_quartile;

-- Q6. How does performance rating relate to attrition?
--     (segmentation; watch for regretted loss at ratings 4-5)
SELECT
    performance_rating,
    COUNT(*) AS employees,
    SUM(is_leaver) AS leavers,
    ROUND(100.0 * SUM(is_leaver) / COUNT(*), 1) AS attrition_pct,
    ROUND(AVG(annual_salary_inr)) AS avg_salary_inr
FROM vw_employee_enriched
GROUP BY performance_rating
ORDER BY performance_rating;

-- Q7. Which managers have the widest span of control, and does team
--     attrition rise with span? (self-join view, RANK within department)
SELECT
    department,
    manager_name,
    active_reports,
    total_reports,
    team_attrition_pct,
    RANK() OVER (PARTITION BY department ORDER BY active_reports DESC) AS span_rank_in_dept
FROM vw_manager_span
ORDER BY active_reports DESC
LIMIT 15;

-- Q8. Does attrition differ by location once department is accounted for?
--     (two-dimensional segmentation)
SELECT
    location,
    COUNT(*) AS employees,
    SUM(is_leaver) AS leavers,
    ROUND(100.0 * SUM(is_leaver) / COUNT(*), 1) AS attrition_pct,
    ROUND(AVG(CASE WHEN is_leaver = 0 THEN annual_salary_inr END)) AS avg_active_salary_inr
FROM vw_employee_enriched
GROUP BY location
ORDER BY attrition_pct DESC;

-- Q9. Which hire cohorts have retained best? Retention by hire year.
--     Older cohorts have had more time to leave, so compare with care.
--     (cohort analysis, CTE)
WITH cohorts AS (
    SELECT hire_year, COUNT(*) AS hired, SUM(is_leaver) AS leavers
    FROM vw_employee_enriched
    GROUP BY hire_year
)
SELECT
    hire_year,
    hired,
    leavers,
    hired - leavers AS still_active,
    ROUND(100.0 * (hired - leavers) / hired, 1) AS retention_pct
FROM cohorts
ORDER BY hire_year;

-- Q10. Are exits accelerating? Quarterly exits with quarter-on-quarter
--      change. (time analysis, LAG)
WITH quarterly AS (
    SELECT
        strftime('%Y', exit_date) || '-Q' ||
            CAST((CAST(strftime('%m', exit_date) AS INTEGER) - 1) / 3 + 1 AS TEXT) AS quarter,
        COUNT(*) AS exits
    FROM employees
    WHERE exit_date IS NOT NULL
    GROUP BY quarter
)
SELECT
    quarter,
    exits,
    LAG(exits) OVER (ORDER BY quarter) AS prev_quarter_exits,
    exits - LAG(exits) OVER (ORDER BY quarter) AS qoq_change
FROM quarterly
ORDER BY quarter;
