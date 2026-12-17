-- 07 Healthcare Operations: schema (SQLite dialect). Synthetic data only.
PRAGMA foreign_keys = ON;

DROP TABLE IF EXISTS appointments;
DROP TABLE IF EXISTS patients;
DROP TABLE IF EXISTS doctors;

CREATE TABLE doctors (
    doctor_id   INTEGER PRIMARY KEY,
    doctor_name TEXT NOT NULL,
    department  TEXT NOT NULL CHECK (department IN
        ('General Medicine','Cardiology','Orthopedics','Pediatrics',
         'Dermatology','Neurology'))
);

CREATE TABLE patients (
    patient_id INTEGER PRIMARY KEY,
    full_name  TEXT NOT NULL,
    age_years  INTEGER NOT NULL CHECK (age_years BETWEEN 0 AND 120),
    gender     TEXT NOT NULL CHECK (gender IN ('Female','Male')),
    city       TEXT NOT NULL
);

CREATE TABLE appointments (
    appointment_id    INTEGER PRIMARY KEY,
    patient_id        INTEGER NOT NULL REFERENCES patients(patient_id),
    doctor_id         INTEGER NOT NULL REFERENCES doctors(doctor_id),
    department        TEXT NOT NULL,
    booked_date       DATE NOT NULL,
    appointment_ts    TIMESTAMP NOT NULL,  -- 'YYYY-MM-DD HH:MM:SS'
    status            TEXT NOT NULL CHECK (status IN ('Completed','NoShow','Cancelled')),
    visit_type        TEXT NOT NULL CHECK (visit_type IN ('New','FollowUp')),
    booking_channel   TEXT NOT NULL CHECK (booking_channel IN ('Online','Phone','WalkIn')),
    wait_minutes      INTEGER CHECK (wait_minutes IS NULL OR wait_minutes >= 0),
    scheduled_minutes INTEGER NOT NULL CHECK (scheduled_minutes > 0),
    CHECK (date(appointment_ts) >= booked_date),
    CHECK ((status = 'Completed' AND wait_minutes IS NOT NULL)
        OR (status <> 'Completed' AND wait_minutes IS NULL))
);

CREATE INDEX idx_appt_doctor_ts ON appointments(doctor_id, appointment_ts);
CREATE INDEX idx_appt_patient   ON appointments(patient_id);
CREATE INDEX idx_appt_dept      ON appointments(department);
CREATE INDEX idx_appt_ts        ON appointments(appointment_ts);
