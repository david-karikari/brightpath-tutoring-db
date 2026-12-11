-- Bright Path Tutoring Centre - SYNTHETIC data for performance experiments only
-- Builds a separate database, brightpath_tutoring_perf_test, and fills it with generated records.
-- None of these records are real. Never run this against brightpath_tutoring.
-- Run from the project folder: psql -h localhost -U postgres -d postgres -f sql/performance/synthetic_scale_data.sql

DROP DATABASE IF EXISTS brightpath_tutoring_perf_test;
CREATE DATABASE brightpath_tutoring_perf_test;

\c brightpath_tutoring_perf_test
\i sql/schema.sql

BEGIN;
SET LOCAL search_path TO brightpath;
SELECT setseed(0.42);

INSERT INTO staff_user (staff_user_id, username, full_name, role)
VALUES (1, 'synthetic.loader', 'Synthetic data loader', 'SYSTEM'),
       (2, 'synthetic.manager', 'Synthetic manager', 'MANAGER');
SELECT setval(pg_get_serial_sequence('brightpath.staff_user', 'staff_user_id'), 2);
SET LOCAL brightpath.staff_user_id = '1';

-- 12 subjects, 40 tutors, 4,000 students
INSERT INTO subject (subject_name)
SELECT unnest(ARRAY['English', 'French', 'Maths', 'Science', 'Biology', 'Chemistry', 'Physics',
                    'History', 'Geography', 'Economics', 'ICT', 'Twi']);

INSERT INTO tutor (full_name)
SELECT 'Synthetic Tutor ' || lpad(n::text, 3, '0')
FROM generate_series(1, 40) AS n;

INSERT INTO student (full_name)
SELECT CASE n WHEN 3 THEN 'Kojo Mensah' WHEN 4 THEN 'Abena Osei'
              ELSE 'Synthetic Student ' || lpad(n::text, 5, '0') END
FROM generate_series(1, 4000) AS n;

-- Each tutor is confirmed for three subjects
INSERT INTO tutor_subject (tutor_id, subject_id, qualification_status, confirmed_by, confirmed_at)
SELECT t.tutor_id, ((t.tutor_id + k * 4) % 12) + 1, 'CONFIRMED', 2, TIMESTAMPTZ '2023-12-01 09:00 Africa/Accra'
FROM tutor AS t
CROSS JOIN generate_series(0, 2) AS k;

-- Every student has an opening rate, and about half have a later change
INSERT INTO student_rate (student_id, effective_from, hourly_rate_ghs, authorized_by, change_reason)
SELECT student_id, DATE '2023-12-01', 40 + (student_id % 5) * 10, 2, 'Synthetic opening rate'
FROM student;

INSERT INTO student_rate (student_id, effective_from, hourly_rate_ghs, authorized_by, change_reason)
SELECT student_id, DATE '2024-03-01' + (student_id % 600)::integer, 50 + (student_id % 5) * 10, 2, 'Synthetic rate change'
FROM student
WHERE student_id % 2 = 0 OR student_id = 3;

-- Two years of sessions: each tutor works five days in seven, four one-hour slots a day
INSERT INTO tutoring_session (tutor_id, subject_id, scheduled_start, duration_minutes, max_participants, status)
SELECT t.tutor_id,
       ((t.tutor_id + ((d + k) % 3) * 4) % 12) + 1,
       (day::timestamp + TIME '14:00' + make_interval(mins => k * 90)) AT TIME ZONE 'Africa/Accra',
       60,
       CASE WHEN random() < 0.1 THEN 3 ELSE 1 END,
       'SCHEDULED'
FROM tutor AS t
CROSS JOIN generate_series(DATE '2024-01-01', DATE '2025-12-31', INTERVAL '1 day') AS day
CROSS JOIN LATERAL (SELECT (day::date - DATE '2024-01-01') AS d) AS dd
CROSS JOIN generate_series(0, 3) AS k
WHERE (d + t.tutor_id) % 7 NOT IN (5, 6);

-- About 1 in 15 first-slot sessions is moved to 20:00 the same day, plus every Science
-- session on 2025-02-19 (so the Q4 query has a rescheduled session to find)
INSERT INTO session_reschedule (tutoring_session_id, previous_start, previous_duration_minutes,
                                new_start, new_duration_minutes, requested_by_party, reason, rescheduled_by)
SELECT ts.tutoring_session_id, ts.scheduled_start, 60,
       ts.scheduled_start + INTERVAL '6 hours', 60, 'STUDENT_FAMILY', 'Synthetic reschedule', 2
FROM tutoring_session AS ts
JOIN subject AS su ON su.subject_id = ts.subject_id
WHERE (ts.scheduled_start AT TIME ZONE 'Africa/Accra')::time = TIME '14:00'
  AND (ts.tutoring_session_id % 15 = 0
       OR (su.subject_name = 'Science' AND (ts.scheduled_start AT TIME ZONE 'Africa/Accra')::date = DATE '2025-02-19'));

-- Past sessions: 3% cancelled, the rest held. Sessions from October 2025 stay scheduled.
UPDATE tutoring_session
SET status = 'CANCELLED', cancelled_by = 2, cancelled_at = scheduled_start - INTERVAL '1 day',
    cancellation_party = (ARRAY['STUDENT_FAMILY', 'TUTOR', 'CENTRE'])[1 + tutoring_session_id % 3]
WHERE scheduled_start < TIMESTAMPTZ '2025-10-01 00:00 Africa/Accra'
  AND tutoring_session_id % 33 = 0;

UPDATE tutoring_session
SET status = 'HELD'
WHERE scheduled_start < TIMESTAMPTZ '2025-10-01 00:00 Africa/Accra'
  AND status = 'SCHEDULED';

-- One student per session, two or three in group sessions. Attendance is filled in for held
-- sessions (about 1 in 12 a no-show); the trigger sets the billed rate for attended students.
-- Abena Osei (student 4) is the student in one rescheduled one-to-one Science session held on
-- 2025-02-19, so the Q4 query has a disputed session to find.
WITH q4_session AS (
    SELECT min(ts.tutoring_session_id) AS tutoring_session_id
    FROM tutoring_session AS ts
    JOIN subject AS su ON su.subject_id = ts.subject_id
    WHERE su.subject_name = 'Science'
      AND ts.max_participants = 1
      AND ts.status = 'HELD'
      AND (ts.scheduled_start AT TIME ZONE 'Africa/Accra')::date = DATE '2025-02-19'
      AND EXISTS (SELECT 1 FROM session_reschedule AS sr WHERE sr.tutoring_session_id = ts.tutoring_session_id)
)
INSERT INTO session_participant (tutoring_session_id, student_id, attendance_status)
SELECT ts.tutoring_session_id,
       CASE WHEN ts.tutoring_session_id = q.tutoring_session_id THEN 4
            ELSE ((ts.tutoring_session_id * 7919 + seat * 1601) % 4000) + 1 END,
       CASE WHEN ts.status <> 'HELD' THEN 'BOOKED'
            WHEN ts.tutoring_session_id = q.tutoring_session_id THEN 'ATTENDED'
            WHEN (ts.tutoring_session_id + seat) % 12 = 0 THEN 'NO_SHOW'
            ELSE 'ATTENDED' END
FROM tutoring_session AS ts
CROSS JOIN q4_session AS q
CROSS JOIN generate_series(0, 2) AS seat
WHERE seat < CASE WHEN ts.max_participants = 1 THEN 1 ELSE 2 + ts.tutoring_session_id % 2 END;

COMMIT;

ANALYZE;

SELECT 'tutor' AS table_name, count(*) AS row_count FROM brightpath.tutor
UNION ALL SELECT 'subject', count(*) FROM brightpath.subject
UNION ALL SELECT 'student', count(*) FROM brightpath.student
UNION ALL SELECT 'student_rate', count(*) FROM brightpath.student_rate
UNION ALL SELECT 'tutoring_session', count(*) FROM brightpath.tutoring_session
UNION ALL SELECT 'session_participant', count(*) FROM brightpath.session_participant
UNION ALL SELECT 'session_reschedule', count(*) FROM brightpath.session_reschedule
UNION ALL SELECT 'audit_log', count(*) FROM brightpath.audit_log;
