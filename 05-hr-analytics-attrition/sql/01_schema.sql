-- 05 HR Analytics & Attrition: schema (SQLite dialect).
-- Snapshot date for all "current" calculations: 2024-12-31.
PRAGMA foreign_keys = ON;

DROP TABLE IF EXISTS employees;

CREATE TABLE employees (
    employee_id        INTEGER PRIMARY KEY,
    full_name          TEXT NOT NULL,
    department         TEXT NOT NULL CHECK (department IN
        ('Engineering','Sales','Support','Marketing','Finance','Operations')),
    job_role           TEXT NOT NULL,
    location           TEXT NOT NULL CHECK (location IN
        ('Bengaluru','Mumbai','Pune','Hyderabad','Remote')),
    manager_id         INTEGER REFERENCES employees(employee_id),
    hire_date          DATE NOT NULL,
    exit_date          DATE,               -- NULL = still employed at snapshot
    annual_salary_inr  INTEGER NOT NULL CHECK (annual_salary_inr > 0),
    performance_rating INTEGER NOT NULL CHECK (performance_rating BETWEEN 1 AND 5),
    CHECK (exit_date IS NULL OR exit_date > hire_date),
    CHECK (manager_id IS NULL OR manager_id <> employee_id)
);

CREATE INDEX idx_emp_department ON employees(department);
CREATE INDEX idx_emp_manager    ON employees(manager_id);
CREATE INDEX idx_emp_hire_date  ON employees(hire_date);
CREATE INDEX idx_emp_exit_date  ON employees(exit_date);
