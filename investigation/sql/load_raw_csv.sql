-- =====================================================================
-- Bright Path Tutoring Centre - existing-system investigation
-- Load the supplied CSV exports, unchanged, into a scratch schema.
--
-- This is NOT the production schema. Every column is staged as text so
-- that the original values are preserved exactly as exported; nothing is
-- trimmed, corrected, de-duplicated or removed. A file-order row number
-- is added so each staged row can be traced back to its line in the file
-- (line = raw_row_no + 1, because line 1 is the header).
--
-- Run from the repository root with psql, e.g.:
--   psql -h <host> -p <port> -U postgres -d postgres -v ON_ERROR_STOP=1 \
--        -f investigation/sql/load_raw_csv.sql
-- \copy reads the files on the client side, so the paths are relative to
-- the directory psql is started from.
-- =====================================================================

DROP SCHEMA IF EXISTS raw_brightpath CASCADE;
CREATE SCHEMA raw_brightpath;
SET search_path = raw_brightpath;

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
    raw_row_no        integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    student_name      text,
    old_rate_ghs      text,
    new_rate_ghs      text,
    effective_from    text,
    changed_by        text
);

CREATE TABLE tutors (
    raw_row_no        integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    tutor             text,
    subjects          text
);

-- CSV with a header row; an empty unquoted field loads as NULL, which is
-- how the export represents "no value" (e.g. rescheduled_from, notes).
\copy sessions (session_id, student_name, guardian_name, guardian_phone, guardian_email, tutor, subject, scheduled_for, duration_min, status, rescheduled_from, hourly_rate_ghs, progress_notes) FROM 'data/sessions.csv' WITH (FORMAT csv, HEADER true)
\copy rate_changes (student_name, old_rate_ghs, new_rate_ghs, effective_from, changed_by) FROM 'data/rate_changes.csv' WITH (FORMAT csv, HEADER true)
\copy tutors (tutor, subjects) FROM 'data/tutors.csv' WITH (FORMAT csv, HEADER true)

-- ---------------------------------------------------------------------
-- Typed, read-only views over the raw rows. They only CAST values; they
-- do not correct, filter or reinterpret anything. If a value could not be
-- cast, creating or querying the view fails loudly instead of hiding it
-- (data_quality_checks.sql verifies every value casts first).
--
-- scheduled_for has no time zone in the export. It is kept as a local
-- wall-clock timestamp (Africa/Accra, UTC+0 - MODEL.md section 6.8).
-- ---------------------------------------------------------------------
CREATE VIEW v_sessions AS
SELECT raw_row_no,
       session_id::integer                    AS session_id,
       student_name,
       guardian_name,
       guardian_phone,
       guardian_email,
       tutor,
       subject,
       scheduled_for::timestamp               AS scheduled_for,
       duration_min::integer                  AS duration_min,
       status,
       rescheduled_from::timestamp            AS rescheduled_from,
       hourly_rate_ghs::numeric(10,2)         AS hourly_rate_ghs,
       progress_notes
FROM sessions;

CREATE VIEW v_rate_changes AS
SELECT raw_row_no,
       student_name,
       old_rate_ghs::numeric(10,2)            AS old_rate_ghs,
       new_rate_ghs::numeric(10,2)            AS new_rate_ghs,
       effective_from::date                   AS effective_from,
       changed_by
FROM rate_changes;

-- One row per (tutor, subject) declared in tutors.csv. The subjects
-- column is a "; "-separated list in a single cell; this view only splits
-- it, it does not change the names.
CREATE VIEW v_tutor_subjects AS
SELECT t.raw_row_no,
       t.tutor,
       btrim(s.subject) AS subject,
       s.ord            AS position_in_list
FROM tutors t
CROSS JOIN LATERAL unnest(string_to_array(t.subjects, ';')) WITH ORDINALITY AS s(subject, ord);

-- Load verification: row counts per file.
SELECT 'sessions'     AS staged_table, count(*) AS rows_loaded FROM sessions
UNION ALL SELECT 'rate_changes', count(*) FROM rate_changes
UNION ALL SELECT 'tutors',       count(*) FROM tutors
ORDER BY 1;
