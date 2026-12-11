-- =====================================================================
-- Bright Path Tutoring Centre - existing-system investigation
-- Data-quality checks against the scratch schema raw_brightpath.
--
-- Prerequisite: investigation/sql/load_raw_csv.sql has been run.
-- Every query is read-only. Suspicious rows are LISTED, never deleted,
-- corrected or reinterpreted. Check IDs (DQ-xx) are referenced from
-- docs/EXISTING_SYSTEM_ASSESSMENT.md.
--
-- Run from the repository root:
--   psql -h <host> -p <port> -U postgres -d postgres -X -v ON_ERROR_STOP=1 \
--        -f investigation/sql/data_quality_checks.sql
-- =====================================================================

SET search_path = raw_brightpath;
\pset footer on
\pset null '(null)'

-- ---------------------------------------------------------------------
\echo '=== DQ-00 Every raw value can be read as its intended type ==='
-- Uses pg_input_is_valid (PostgreSQL 16+). A non-zero count means the
-- typed views would fail and the value needs investigating.
SELECT 'sessions.session_id integer'          AS check_name, count(*) FILTER (WHERE NOT pg_input_is_valid(session_id, 'integer'))            AS invalid_values FROM sessions
UNION ALL SELECT 'sessions.scheduled_for timestamp',   count(*) FILTER (WHERE NOT pg_input_is_valid(scheduled_for, 'timestamp')) FROM sessions
UNION ALL SELECT 'sessions.duration_min integer',      count(*) FILTER (WHERE NOT pg_input_is_valid(duration_min, 'integer')) FROM sessions
UNION ALL SELECT 'sessions.rescheduled_from timestamp',count(*) FILTER (WHERE rescheduled_from IS NOT NULL AND NOT pg_input_is_valid(rescheduled_from, 'timestamp')) FROM sessions
UNION ALL SELECT 'sessions.hourly_rate_ghs numeric',   count(*) FILTER (WHERE NOT pg_input_is_valid(hourly_rate_ghs, 'numeric')) FROM sessions
UNION ALL SELECT 'rate_changes.old_rate_ghs numeric',  count(*) FILTER (WHERE NOT pg_input_is_valid(old_rate_ghs, 'numeric')) FROM rate_changes
UNION ALL SELECT 'rate_changes.new_rate_ghs numeric',  count(*) FILTER (WHERE NOT pg_input_is_valid(new_rate_ghs, 'numeric')) FROM rate_changes
UNION ALL SELECT 'rate_changes.effective_from date',   count(*) FILTER (WHERE NOT pg_input_is_valid(effective_from, 'date')) FROM rate_changes;

-- ---------------------------------------------------------------------
\echo '=== DQ-01 Profile of the export ==='
SELECT count(*)                                   AS session_rows,
       count(DISTINCT session_id)                 AS distinct_session_ids,
       count(DISTINCT student_name)               AS students,
       count(DISTINCT guardian_name)              AS guardian_names,
       count(DISTINCT tutor)                      AS tutors_in_sessions,
       count(DISTINCT subject)                    AS subjects_in_sessions,
       min(scheduled_for)                         AS first_slot,
       max(scheduled_for)                         AS last_slot
FROM v_sessions;

SELECT status, count(*) AS rows
FROM v_sessions GROUP BY status ORDER BY rows DESC, status;

-- ---------------------------------------------------------------------
\echo '=== DQ-02a Tutor double-booking: same tutor, overlapping time slots (all statuses shown) ==='
-- Slot = [scheduled_for, scheduled_for + duration_min). Pairs are listed
-- whatever their status; both_went_ahead says whether neither row was
-- CANCELLED or RESCHEDULED, i.e. the tutor really was in two places.
SELECT a.tutor,
       a.session_id  AS session_a, a.student_name AS student_a, a.subject AS subject_a, a.status AS status_a,
       b.session_id  AS session_b, b.student_name AS student_b, b.subject AS subject_b, b.status AS status_b,
       a.scheduled_for AS slot_a_start, b.scheduled_for AS slot_b_start,
       (a.status NOT IN ('CANCELLED','RESCHEDULED') AND b.status NOT IN ('CANCELLED','RESCHEDULED')) AS both_went_ahead
FROM v_sessions a
JOIN v_sessions b
  ON a.tutor = b.tutor
 AND a.session_id < b.session_id
 AND tsrange(a.scheduled_for, a.scheduled_for + make_interval(mins => a.duration_min))
  && tsrange(b.scheduled_for, b.scheduled_for + make_interval(mins => b.duration_min))
ORDER BY a.scheduled_for, a.session_id;

\echo '=== DQ-02b Student double-booking: same student, overlapping time slots ==='
SELECT a.student_name,
       a.session_id AS session_a, a.tutor AS tutor_a, a.status AS status_a,
       b.session_id AS session_b, b.tutor AS tutor_b, b.status AS status_b,
       a.scheduled_for AS slot_a_start, b.scheduled_for AS slot_b_start
FROM v_sessions a
JOIN v_sessions b
  ON a.student_name = b.student_name
 AND a.session_id < b.session_id
 AND tsrange(a.scheduled_for, a.scheduled_for + make_interval(mins => a.duration_min))
  && tsrange(b.scheduled_for, b.scheduled_for + make_interval(mins => b.duration_min))
ORDER BY a.scheduled_for;

-- ---------------------------------------------------------------------
\echo '=== DQ-03a Tutors and subjects: names used in sessions vs tutors.csv ==='
SELECT 'tutor in sessions but not in tutors.csv' AS issue, s.tutor AS value
FROM (SELECT DISTINCT tutor FROM v_sessions) s
WHERE s.tutor NOT IN (SELECT tutor FROM tutors)
UNION ALL
SELECT 'subject in sessions but taught by nobody in tutors.csv', s.subject
FROM (SELECT DISTINCT subject FROM v_sessions) s
WHERE s.subject NOT IN (SELECT subject FROM v_tutor_subjects)
ORDER BY 1, 2;

\echo '=== DQ-03b Tutor-subject pairs used in sessions that tutors.csv does not list ==='
SELECT s.tutor, s.subject,
       count(*)                                         AS sessions,
       count(*) FILTER (WHERE s.status = 'COMPLETED')   AS completed,
       count(*) FILTER (WHERE s.status = 'NO_SHOW')     AS no_show,
       count(*) FILTER (WHERE s.status = 'CANCELLED')   AS cancelled,
       count(*) FILTER (WHERE s.status = 'RESCHEDULED') AS rescheduled,
       string_agg(s.session_id::text, ', ' ORDER BY s.session_id) AS session_ids
FROM v_sessions s
LEFT JOIN v_tutor_subjects ts ON ts.tutor = s.tutor AND ts.subject = s.subject
WHERE ts.tutor IS NULL
GROUP BY s.tutor, s.subject
ORDER BY s.tutor, s.subject;

\echo '=== DQ-03c Size of the tutor-subject conflict ==='
SELECT count(*)                                         AS sessions_with_unlisted_pair,
       count(*) FILTER (WHERE s.status = 'COMPLETED')   AS of_which_completed,
       (SELECT count(*) FROM v_sessions)                AS all_sessions,
       count(DISTINCT (s.tutor, s.subject))             AS unlisted_pairs
FROM v_sessions s
LEFT JOIN v_tutor_subjects ts ON ts.tutor = s.tutor AND ts.subject = s.subject
WHERE ts.tutor IS NULL;

\echo '=== DQ-03d Declared tutor-subject pairs never used in any session ==='
SELECT ts.tutor, ts.subject
FROM v_tutor_subjects ts
WHERE NOT EXISTS (SELECT 1 FROM v_sessions s WHERE s.tutor = ts.tutor AND s.subject = ts.subject)
ORDER BY 1, 2;

-- ---------------------------------------------------------------------
\echo '=== DQ-04a Rate shown in sessions.csv per student (the export shows one value per student) ==='
SELECT s.student_name,
       count(*)                                                   AS rows,
       string_agg(DISTINCT s.hourly_rate_ghs::text, ', ')         AS rates_shown_in_export,
       min(s.scheduled_for)::date                                 AS first_session,
       max(s.scheduled_for)::date                                 AS last_session,
       EXISTS (SELECT 1 FROM v_rate_changes r WHERE r.student_name = s.student_name) AS has_rate_history
FROM v_sessions s
GROUP BY s.student_name
ORDER BY s.student_name;

\echo '=== DQ-04b Rate log vs the rate shown in sessions.csv ==='
SELECT r.student_name, r.old_rate_ghs, r.new_rate_ghs, r.effective_from, r.changed_by,
       string_agg(DISTINCT s.hourly_rate_ghs::text, ', ') AS rate_shown_in_export
FROM v_rate_changes r
LEFT JOIN v_sessions s ON s.student_name = r.student_name
GROUP BY r.raw_row_no, r.student_name, r.old_rate_ghs, r.new_rate_ghs, r.effective_from, r.changed_by
ORDER BY r.student_name;

\echo '=== DQ-04c Sessions whose exported rate differs from the rate in force on the session date ==='
-- Rate in force: for students in rate_changes, old_rate before
-- effective_from and new_rate from it. Students with no logged change
-- cannot be checked (no history exists), so they are not listed here.
SELECT s.session_id, s.student_name, s.scheduled_for::date AS session_date, s.status,
       s.hourly_rate_ghs AS rate_in_export,
       CASE WHEN s.scheduled_for::date < r.effective_from THEN r.old_rate_ghs ELSE r.new_rate_ghs END AS rate_in_force,
       s.hourly_rate_ghs
         - CASE WHEN s.scheduled_for::date < r.effective_from THEN r.old_rate_ghs ELSE r.new_rate_ghs END AS overstated_by
FROM v_sessions s
JOIN v_rate_changes r ON r.student_name = s.student_name
WHERE s.hourly_rate_ghs
   <> CASE WHEN s.scheduled_for::date < r.effective_from THEN r.old_rate_ghs ELSE r.new_rate_ghs END
ORDER BY s.scheduled_for;

\echo '=== DQ-04d Students with more than one logged change, or a change that does not follow the previous one ==='
-- Checks that each logged change starts from the rate the previous change
-- ended on. With at most one change per student there is nothing to chain.
SELECT student_name, count(*) AS logged_changes
FROM v_rate_changes GROUP BY student_name HAVING count(*) > 1;

-- ---------------------------------------------------------------------
\echo '=== DQ-05 Student and guardian details repeated on every session row ==='
SELECT student_name,
       count(*)                                         AS rows_repeating_details,
       count(DISTINCT guardian_name)                    AS distinct_guardian_names,
       count(DISTINCT guardian_phone)                   AS distinct_phones,
       count(DISTINCT guardian_email)                   AS distinct_emails_exact,
       count(DISTINCT lower(guardian_email))            AS distinct_emails_ignoring_case
FROM v_sessions
GROUP BY student_name
ORDER BY student_name;

\echo '=== DQ-05b Total copies of guardian contact details ==='
SELECT count(*)                                         AS session_rows,
       count(DISTINCT (guardian_name, guardian_phone, lower(guardian_email))) AS distinct_guardian_records,
       count(*) * 3                                     AS guardian_values_stored,
       count(DISTINCT (guardian_name, guardian_phone, lower(guardian_email))) * 3 AS guardian_values_needed
FROM v_sessions;

-- ---------------------------------------------------------------------
\echo '=== DQ-06a Guardian contact values that differ between rows for the same student ==='
SELECT student_name, guardian_name, guardian_phone, guardian_email,
       count(*) AS rows,
       string_agg(session_id::text, ', ' ORDER BY session_id) AS session_ids
FROM v_sessions
WHERE student_name IN (
    SELECT student_name FROM v_sessions
    GROUP BY student_name
    HAVING count(DISTINCT (guardian_name, guardian_phone, guardian_email)) > 1)
GROUP BY student_name, guardian_name, guardian_phone, guardian_email
ORDER BY student_name, rows DESC;

\echo '=== DQ-06b Contact values shared between different students (possible siblings or copy errors) ==='
SELECT 'phone' AS field, guardian_phone AS value, string_agg(DISTINCT student_name, ', ') AS students
FROM v_sessions GROUP BY guardian_phone HAVING count(DISTINCT student_name) > 1
UNION ALL
SELECT 'email (ignoring case)', lower(guardian_email), string_agg(DISTINCT student_name, ', ')
FROM v_sessions GROUP BY lower(guardian_email) HAVING count(DISTINCT student_name) > 1;

\echo '=== DQ-06c Contact value formats ==='
-- Ghana mobile numbers are 10 digits starting with 0. The email check is
-- a simple shape test, not full validation.
SELECT count(*) FILTER (WHERE guardian_phone !~ '^0[0-9]{9}$')            AS phones_not_10_digits_starting_0,
       count(*) FILTER (WHERE guardian_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$') AS emails_wrong_shape,
       count(*) FILTER (WHERE guardian_email <> lower(guardian_email))     AS emails_with_upper_case
FROM v_sessions;

\echo '=== DQ-06d Person names that collide across roles ==='
-- A guardian whose recorded name is identical to a tutor's name.
SELECT DISTINCT s.guardian_name AS name, 'guardian of ' || s.student_name AS role_1, 'tutor' AS role_2
FROM v_sessions s
WHERE s.guardian_name IN (SELECT tutor FROM tutors);

-- ---------------------------------------------------------------------
\echo '=== DQ-07a Attendance outcome by student (all rows, all dates) ==='
SELECT student_name,
       count(*)                                         AS rows,
       count(*) FILTER (WHERE status = 'COMPLETED')     AS completed,
       count(*) FILTER (WHERE status = 'NO_SHOW')       AS no_show,
       count(*) FILTER (WHERE status = 'CANCELLED')     AS cancelled,
       count(*) FILTER (WHERE status = 'RESCHEDULED')   AS rescheduled
FROM v_sessions
GROUP BY student_name
ORDER BY count(*) FILTER (WHERE status IN ('NO_SHOW','CANCELLED')) DESC, student_name;

\echo '=== DQ-07b Attendance outcome by tutor ==='
SELECT tutor,
       count(*)                                         AS rows,
       count(*) FILTER (WHERE status = 'COMPLETED')     AS completed,
       count(*) FILTER (WHERE status = 'NO_SHOW')       AS no_show,
       count(*) FILTER (WHERE status = 'CANCELLED')     AS cancelled,
       count(*) FILTER (WHERE status = 'RESCHEDULED')   AS rescheduled
FROM v_sessions
GROUP BY tutor
ORDER BY tutor;

\echo '=== DQ-07c Recurring missed slot: same student, tutor, subject, weekday and time ==='
SELECT student_name, tutor, subject,
       to_char(scheduled_for, 'Dy HH24:MI')             AS weekly_slot,
       string_agg(scheduled_for::date || ' ' || status, '; ' ORDER BY scheduled_for) AS occurrences
FROM v_sessions
GROUP BY student_name, tutor, subject, to_char(scheduled_for, 'Dy HH24:MI')
HAVING count(*) > 1
ORDER BY student_name;

-- ---------------------------------------------------------------------
\echo '=== DQ-08a Rescheduling links: each row with rescheduled_from, matched to the row it replaced ==='
-- The export has no reference to the earlier row; the only link is the
-- old date-time. A predecessor is a row for the same student, tutor and
-- subject whose scheduled_for equals rescheduled_from.
SELECT r.session_id                      AS session_id,
       r.scheduled_for, r.status, r.rescheduled_from,
       p.session_id                      AS predecessor_session_id,
       p.status                          AS predecessor_status,
       (SELECT count(*) FROM v_sessions x
         WHERE x.student_name = r.student_name AND x.scheduled_for = r.rescheduled_from) AS candidate_predecessors
FROM v_sessions r
LEFT JOIN v_sessions p
  ON p.student_name = r.student_name AND p.tutor = r.tutor AND p.subject = r.subject
 AND p.scheduled_for = r.rescheduled_from
WHERE r.rescheduled_from IS NOT NULL
ORDER BY r.scheduled_for;

\echo '=== DQ-08b Rescheduling chains reconstructed end to end ==='
WITH RECURSIVE chain AS (
    -- chain heads: rows that replaced nothing but were themselves replaced
    SELECT h.session_id AS head_id, h.session_id, h.scheduled_for, h.status, 1 AS step
    FROM v_sessions h
    WHERE h.rescheduled_from IS NULL
      AND EXISTS (SELECT 1 FROM v_sessions n
                  WHERE n.student_name = h.student_name AND n.tutor = h.tutor
                    AND n.subject = h.subject AND n.rescheduled_from = h.scheduled_for)
    UNION ALL
    SELECT c.head_id, n.session_id, n.scheduled_for, n.status, c.step + 1
    FROM chain c
    JOIN v_sessions p ON p.session_id = c.session_id
    JOIN v_sessions n
      ON n.student_name = p.student_name AND n.tutor = p.tutor
     AND n.subject = p.subject AND n.rescheduled_from = p.scheduled_for
)
SELECT c.head_id, c.step, c.session_id, s.student_name, s.tutor, s.subject,
       c.scheduled_for, c.status
FROM chain c JOIN v_sessions s ON s.session_id = c.session_id
ORDER BY c.head_id, c.step;

\echo '=== DQ-08c Status consistency within rescheduling ==='
SELECT 'RESCHEDULED row with no later row pointing back to it' AS issue, s.session_id, s.scheduled_for, s.status
FROM v_sessions s
WHERE s.status = 'RESCHEDULED'
  AND NOT EXISTS (SELECT 1 FROM v_sessions n
                  WHERE n.student_name = s.student_name AND n.tutor = s.tutor
                    AND n.subject = s.subject AND n.rescheduled_from = s.scheduled_for)
UNION ALL
SELECT 'row replaced by a later row but not marked RESCHEDULED', s.session_id, s.scheduled_for, s.status
FROM v_sessions s
WHERE s.status <> 'RESCHEDULED'
  AND EXISTS (SELECT 1 FROM v_sessions n
              WHERE n.student_name = s.student_name AND n.tutor = s.tutor
                AND n.subject = s.subject AND n.rescheduled_from = s.scheduled_for)
UNION ALL
SELECT 'rescheduled_from does not match any earlier row', s.session_id, s.scheduled_for, s.status
FROM v_sessions s
WHERE s.rescheduled_from IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM v_sessions p
                  WHERE p.student_name = s.student_name AND p.scheduled_for = s.rescheduled_from)
ORDER BY 1, 2;

\echo '=== DQ-08d What the export does not record about a reschedule ==='
-- Columns available per reschedule: only the old date-time. Listed for
-- the report; no who / when / why / requested-by exists in any file.
SELECT column_name
FROM information_schema.columns
WHERE table_schema = 'raw_brightpath' AND table_name = 'sessions'
  AND column_name ~ 'resched|reason|by|changed|requested'
ORDER BY ordinal_position;

-- ---------------------------------------------------------------------
\echo '=== DQ-09a Progress notes by status ==='
SELECT status,
       count(*)                                    AS rows,
       count(progress_notes)                       AS with_note,
       count(*) - count(progress_notes)            AS without_note
FROM v_sessions GROUP BY status ORDER BY status;

\echo '=== DQ-09b The same note text reused across sessions ==='
SELECT progress_notes,
       count(*)                                    AS times_used,
       count(DISTINCT student_name)                AS students,
       string_agg(DISTINCT subject, ', ')          AS subjects,
       string_agg(session_id::text, ', ' ORDER BY session_id) AS session_ids
FROM v_sessions
WHERE progress_notes IS NOT NULL
GROUP BY progress_notes
ORDER BY times_used DESC;

\echo '=== DQ-09c Notes whose content does not fit the session subject (keyword heuristic) ==='
-- Heuristic, not proof: "fractions"/"decimals" are maths topics; "essay"
-- and "reading aloud" are language topics. Listed for human review.
SELECT session_id, student_name, subject, status, progress_notes,
       CASE WHEN progress_notes ~* 'fraction|decimal'       THEN 'Maths'
            WHEN progress_notes ~* 'essay|reading aloud'    THEN 'English/French'
       END AS topic_suggested_by_note
FROM v_sessions
WHERE (progress_notes ~* 'fraction|decimal'    AND subject <> 'Maths')
   OR (progress_notes ~* 'essay|reading aloud' AND subject NOT IN ('English','French'))
ORDER BY session_id;

\echo '=== DQ-09d Notes on sessions that did not take place ==='
SELECT session_id, student_name, status, progress_notes
FROM v_sessions
WHERE progress_notes IS NOT NULL AND status <> 'COMPLETED';

\echo '=== DQ-09e Who wrote each note and when ==='
-- No author or timestamp column exists for notes in the export.
SELECT count(*) AS note_author_or_time_columns
FROM information_schema.columns
WHERE table_schema = 'raw_brightpath' AND table_name = 'sessions'
  AND column_name ~ 'note' AND column_name <> 'progress_notes';

-- ---------------------------------------------------------------------
\echo '=== DQ-10 Missing values per column (sessions.csv) ==='
SELECT count(*) FILTER (WHERE session_id       IS NULL) AS session_id,
       count(*) FILTER (WHERE student_name     IS NULL) AS student_name,
       count(*) FILTER (WHERE guardian_name    IS NULL) AS guardian_name,
       count(*) FILTER (WHERE guardian_phone   IS NULL) AS guardian_phone,
       count(*) FILTER (WHERE guardian_email   IS NULL) AS guardian_email,
       count(*) FILTER (WHERE tutor            IS NULL) AS tutor,
       count(*) FILTER (WHERE subject          IS NULL) AS subject,
       count(*) FILTER (WHERE scheduled_for    IS NULL) AS scheduled_for,
       count(*) FILTER (WHERE duration_min     IS NULL) AS duration_min,
       count(*) FILTER (WHERE status           IS NULL) AS status,
       count(*) FILTER (WHERE rescheduled_from IS NULL) AS rescheduled_from,
       count(*) FILTER (WHERE hourly_rate_ghs  IS NULL) AS hourly_rate_ghs,
       count(*) FILTER (WHERE progress_notes   IS NULL) AS progress_notes
FROM sessions;

\echo '=== DQ-10b Values with leading/trailing spaces (any file) ==='
SELECT 'sessions' AS file, count(*) AS rows_with_padded_values
FROM sessions
WHERE student_name <> btrim(student_name) OR guardian_name <> btrim(guardian_name)
   OR tutor <> btrim(tutor) OR subject <> btrim(subject) OR status <> btrim(status)
   OR guardian_email <> btrim(guardian_email) OR guardian_phone <> btrim(guardian_phone)
UNION ALL
SELECT 'rate_changes', count(*) FROM rate_changes
WHERE student_name <> btrim(student_name) OR changed_by <> btrim(changed_by)
UNION ALL
SELECT 'tutors', count(*) FROM tutors WHERE tutor <> btrim(tutor);

-- ---------------------------------------------------------------------
\echo '=== DQ-11 Statuses, durations and rates outside the expected values ==='
SELECT 'status not in the four documented values' AS issue, count(*) AS rows
FROM v_sessions WHERE status NOT IN ('COMPLETED','CANCELLED','NO_SHOW','RESCHEDULED')
UNION ALL SELECT 'status not upper case', count(*) FROM v_sessions WHERE status <> upper(status)
UNION ALL SELECT 'duration not 60 minutes', count(*) FROM v_sessions WHERE duration_min <> 60
UNION ALL SELECT 'duration <= 0', count(*) FROM v_sessions WHERE duration_min <= 0
UNION ALL SELECT 'rate <= 0', count(*) FROM v_sessions WHERE hourly_rate_ghs <= 0
UNION ALL SELECT 'rate change with new = old', count(*) FROM v_rate_changes WHERE new_rate_ghs = old_rate_ghs
UNION ALL SELECT 'session after "today" (2025-02-28)', count(*) FROM v_sessions WHERE scheduled_for >= '2025-03-01'
UNION ALL SELECT 'session before February 2025', count(*) FROM v_sessions WHERE scheduled_for < '2025-02-01';

-- ---------------------------------------------------------------------
\echo '=== DQ-12a Row order: session_id order vs date order ==='
-- Rows whose id is higher than a row that takes place later: the file
-- is not a chronological log and ids say nothing about booking order.
SELECT s.session_id, s.scheduled_for, s.status,
       (SELECT max(p.session_id) FROM v_sessions p WHERE p.scheduled_for > s.scheduled_for AND p.session_id < s.session_id) AS lower_id_that_is_later
FROM v_sessions s
WHERE EXISTS (SELECT 1 FROM v_sessions p WHERE p.scheduled_for > s.scheduled_for AND p.session_id < s.session_id)
ORDER BY s.session_id;

\echo '=== DQ-12b Duplicate session identifiers ==='
SELECT session_id, count(*) FROM v_sessions GROUP BY session_id HAVING count(*) > 1;

\echo '=== DQ-12c Who changed rates ==='
SELECT changed_by, count(*) AS changes FROM v_rate_changes GROUP BY changed_by;

\echo '=== DQ-12d Bookings at the same time for the same tutor that are both recorded as delivered and billed ==='
SELECT a.tutor, a.scheduled_for,
       a.session_id AS session_a, a.student_name AS student_a, a.subject AS subject_a, a.hourly_rate_ghs AS rate_a,
       b.session_id AS session_b, b.student_name AS student_b, b.subject AS subject_b, b.hourly_rate_ghs AS rate_b
FROM v_sessions a JOIN v_sessions b
  ON a.tutor = b.tutor AND a.scheduled_for = b.scheduled_for AND a.session_id < b.session_id
WHERE a.status = 'COMPLETED' AND b.status = 'COMPLETED';
