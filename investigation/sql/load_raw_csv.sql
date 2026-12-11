-- =====================================================================
-- Bright Path Tutoring Centre - load the CSV exports for investigation
--
-- Step 1. Run this whole file in pgAdmin (Query Tool).
--         It creates the scratch schema raw_brightpath with one table per
--         CSV file. Every column is text, so values are kept exactly as
--         exported. If raw_brightpath already exists it is rebuilt empty.
--
-- Step 2. Load each CSV with pgAdmin's Import/Export Data dialog:
--         right-click the table (raw_brightpath > Tables) > Import/Export Data
--           - Import, Filename: data/<table>.csv, Format: csv
--           - Options: Header on
--           - Columns: remove raw_row_no (it is numbered automatically)
--         sessions <- data/sessions.csv, rate_changes <- data/rate_changes.csv,
--         tutors <- data/tutors.csv
--
-- Step 3. Run the check query at the bottom: expect sessions 41,
--         rate_changes 2, tutors 4.
-- =====================================================================

DROP SCHEMA IF EXISTS raw_brightpath CASCADE;
CREATE SCHEMA raw_brightpath;
SET search_path TO raw_brightpath;

-- raw_row_no is the row's position in the file (file line = raw_row_no + 1).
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

-- Typed views: they only convert the text to numbers and dates; nothing is
-- corrected or filtered. scheduled_for has no time zone in the export and
-- is read as local (Accra) time.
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

-- tutors.csv lists several subjects in one cell ("Maths; Science");
-- this view gives one row per tutor and subject.
CREATE VIEW v_tutor_subjects AS
SELECT t.raw_row_no,
       t.tutor,
       btrim(s.subject) AS subject,
       s.ord            AS position_in_list
FROM tutors t
CROSS JOIN LATERAL unnest(string_to_array(t.subjects, ';')) WITH ORDINALITY AS s(subject, ord);

-- Check (after importing the CSVs): rows loaded per file.
SELECT 'sessions' AS staged_table, count(*) AS rows_loaded FROM raw_brightpath.sessions
UNION ALL SELECT 'rate_changes', count(*) FROM raw_brightpath.rate_changes
UNION ALL SELECT 'tutors',       count(*) FROM raw_brightpath.tutors
ORDER BY 1;
