-- Bright Path Tutoring Centre - load the CSV exports for investigation

DROP SCHEMA IF EXISTS raw_brightpath CASCADE;
CREATE SCHEMA raw_brightpath;
SET search_path TO raw_brightpath;

CREATE TABLE sessions (
    raw_row_no        integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    session_id        text,
    student_name      text,
    guardian_name     text,
    guardian_phone    text,
    guardian_email    text,
    tutor             text,
    subject           text,
    scheduled_for     text,
    duration_min      text,
    status            text,
    rescheduled_from  text,
    hourly_rate_ghs   text,
    progress_notes    text
);

CREATE TABLE rate_changes (
    raw_row_no      integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    student_name    text,
    old_rate_ghs    text,
    new_rate_ghs    text,
    effective_from  text,
    changed_by      text
);

CREATE TABLE tutors (
    raw_row_no  integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    tutor       text,
    subjects    text
);

\copy sessions (session_id, student_name, guardian_name, guardian_phone, guardian_email, tutor, subject, scheduled_for, duration_min, status, rescheduled_from, hourly_rate_ghs, progress_notes) FROM 'data/sessions.csv' WITH (FORMAT csv, HEADER true)
\copy rate_changes (student_name, old_rate_ghs, new_rate_ghs, effective_from, changed_by) FROM 'data/rate_changes.csv' WITH (FORMAT csv, HEADER true)
\copy tutors (tutor, subjects) FROM 'data/tutors.csv' WITH (FORMAT csv, HEADER true)

CREATE VIEW v_sessions AS
SELECT raw_row_no,
       session_id::integer             AS session_id,
       student_name,
       guardian_name,
       guardian_phone,
       guardian_email,
       tutor,
       subject,
       scheduled_for::timestamp        AS scheduled_for,
       duration_min::integer           AS duration_min,
       status,
       rescheduled_from::timestamp     AS rescheduled_from,
       hourly_rate_ghs::numeric(10,2)  AS hourly_rate_ghs,
       progress_notes
FROM sessions;

CREATE VIEW v_rate_changes AS
SELECT raw_row_no,
       student_name,
       old_rate_ghs::numeric(10,2)     AS old_rate_ghs,
       new_rate_ghs::numeric(10,2)     AS new_rate_ghs,
       effective_from::date            AS effective_from,
       changed_by
FROM rate_changes;

CREATE VIEW v_tutor_subjects AS
SELECT t.raw_row_no,
       t.tutor,
       btrim(s.subject) AS subject,
       s.ord            AS position_in_list
FROM tutors t
CROSS JOIN LATERAL unnest(string_to_array(t.subjects, ';')) WITH ORDINALITY AS s(subject, ord);
