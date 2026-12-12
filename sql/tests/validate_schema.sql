-- Bright Path Tutoring Centre - schema tests: allowed actions

BEGIN;
SET LOCAL search_path TO brightpath, public;

-- Each test records its result here. A result that differs from the expected value
-- is refused by the CHECK, so the run stops with an error naming the test.
CREATE TEMP TABLE check_result (
    test     text PRIMARY KEY,
    expected text NOT NULL,
    actual   text,
    CONSTRAINT result_matches_expected CHECK (actual IS NOT DISTINCT FROM expected)
) ON COMMIT DROP;

-- Structure

-- A01 Tables in schema brightpath
-- Expected: 14
INSERT INTO check_result
SELECT 'A01', '14', count(*)::text
FROM information_schema.tables
WHERE table_schema = 'brightpath' AND table_type = 'BASE TABLE';

-- A02 Date/time columns without a time zone
-- Expected: 0
INSERT INTO check_result
SELECT 'A02', '0', count(*)::text
FROM information_schema.columns
WHERE table_schema = 'brightpath'
  AND data_type IN ('timestamp without time zone', 'time without time zone', 'time with time zone');

-- A03 Cascading deletes other than on student_guardian
-- Expected: 0
INSERT INTO check_result
SELECT 'A03', '0', count(*)::text
FROM pg_constraint
WHERE contype = 'f' AND confdeltype = 'c'
  AND connamespace = 'brightpath'::regnamespace
  AND conrelid <> 'brightpath.student_guardian'::regclass;

-- A04 Double-booking constraint
-- Expected: 1
INSERT INTO check_result
SELECT 'A04', '1', count(*)::text
FROM pg_constraint
WHERE conname = 'tutoring_session_no_tutor_overlap' AND contype = 'x';

-- Test data
SET LOCAL brightpath.staff_user_id = '900001';
INSERT INTO staff_user (staff_user_id, username, full_name, role) VALUES
    (900001, 'test.manager', 'Test Manager', 'MANAGER'),
    (900002, 'test.import',  'Test Import',  'SYSTEM');

INSERT INTO tutor (tutor_id, full_name) VALUES (900001, 'Tutor A'), (900002, 'Tutor B');
INSERT INTO subject (subject_id, subject_name) VALUES (900001, 'Test Maths'), (900002, 'Test Science');
INSERT INTO tutor_subject VALUES
    (900001, 900001, 'CONFIRMED', 900001, now()),
    (900001, 900002, 'UNVERIFIED', NULL, NULL),
    (900002, 900001, 'CONFIRMED', 900001, now());
INSERT INTO student (student_id, full_name) VALUES
    (900001, 'Student One'), (900002, 'Student Two'), (900003, 'Student Three');
INSERT INTO student_rate (student_rate_id, student_id, effective_from, hourly_rate_ghs, authorized_by) VALUES
    (900001, 900001, '2025-02-01', 50, 900001),
    (900002, 900001, '2025-02-15', 60, 900001),
    (900003, 900002, '2025-02-01', 80, 900001),
    (900004, 900003, '2025-02-01', 70, 900001);

-- Booking times

-- A05 Back-to-back sessions, another tutor at the same time, rebooking a cancelled slot,
--     and a legacy session on an UNVERIFIED pair, booked by a SYSTEM staff user
-- Expected: 3 scheduled | 1 cancelled for Tutor A
INSERT INTO tutoring_session (tutoring_session_id, tutor_id, subject_id, scheduled_start, duration_minutes)
VALUES (900001, 900001, 900001, '2030-03-04 15:00+00', 60),
       (900002, 900001, 900001, '2030-03-04 16:00+00', 60),
       (900003, 900002, 900001, '2030-03-04 15:00+00', 60);
UPDATE tutoring_session SET status = 'CANCELLED', cancelled_by = 900001, cancelled_at = now(), cancellation_party = 'CENTRE'
WHERE tutoring_session_id = 900001;
INSERT INTO tutoring_session (tutoring_session_id, tutor_id, subject_id, scheduled_start, duration_minutes)
VALUES (900004, 900001, 900001, '2030-03-04 15:00+00', 60);
SET LOCAL brightpath.staff_user_id = '900002';
SET LOCAL brightpath.legacy_import = 'on';
INSERT INTO tutoring_session (tutoring_session_id, tutor_id, subject_id, scheduled_start, duration_minutes)
VALUES (900005, 900001, 900002, '2030-05-02 09:00+00', 60);
SET LOCAL brightpath.legacy_import = '';
SET LOCAL brightpath.staff_user_id = '900001';
INSERT INTO check_result
SELECT 'A05', '3 | 1',
       count(*) FILTER (WHERE status = 'SCHEDULED') || ' | ' || count(*) FILTER (WHERE status = 'CANCELLED')
FROM tutoring_session WHERE tutor_id = 900001;

-- Rates

-- A06 The same effective date for a different student
-- Expected: 2
INSERT INTO student_rate (student_id, effective_from, hourly_rate_ghs, authorized_by)
VALUES (900002, '2025-02-15', 85, 900001);
INSERT INTO check_result
SELECT 'A06', '2', count(*)::text FROM student_rate WHERE student_id >= 900001 AND effective_from = '2025-02-15';

-- Group capacity

-- A07 Two students join, one withdraws, the place is reused, capacity is raised,
--     the withdrawn student returns, and a booking mistake is removed
-- Expected: 2
INSERT INTO tutoring_session (tutoring_session_id, tutor_id, subject_id, scheduled_start, duration_minutes, max_participants)
VALUES (900010, 900002, 900001, '2030-03-05 10:00+00', 60, 2);
INSERT INTO session_participant (tutoring_session_id, student_id) VALUES (900010, 900001), (900010, 900002);
UPDATE session_participant SET attendance_status = 'WITHDRAWN', withdrawn_at = now()
WHERE tutoring_session_id = 900010 AND student_id = 900002;
INSERT INTO session_participant (tutoring_session_id, student_id) VALUES (900010, 900003);
UPDATE tutoring_session SET max_participants = 3 WHERE tutoring_session_id = 900010;
UPDATE session_participant SET attendance_status = 'BOOKED', withdrawn_at = NULL
WHERE tutoring_session_id = 900010 AND student_id = 900002;
DELETE FROM session_participant WHERE tutoring_session_id = 900010 AND student_id = 900003;
INSERT INTO check_result
SELECT 'A07', '2', count(*)::text FROM session_participant WHERE tutoring_session_id = 900010 AND attendance_status = 'BOOKED';

-- A08 A one-to-one session takes one student
-- Expected: 1
INSERT INTO session_participant (tutoring_session_id, student_id) VALUES (900002, 900001);
INSERT INTO check_result
SELECT 'A08', '1', count(*)::text FROM session_participant WHERE tutoring_session_id = 900002;

-- Attendance and billed rates

-- A09 Billed rate on either side of the 15 Feb rate change
-- Expected: 50.00 | 60.00 (sessions 900020, 900021)
INSERT INTO tutoring_session (tutoring_session_id, tutor_id, subject_id, scheduled_start, duration_minutes, max_participants)
VALUES (900020, 900001, 900001, '2025-02-14 23:30+00', 60, 2);
INSERT INTO session_participant (tutoring_session_id, student_id) VALUES (900020, 900001);
UPDATE tutoring_session SET status = 'HELD' WHERE tutoring_session_id = 900020;
UPDATE session_participant SET attendance_status = 'ATTENDED'
WHERE tutoring_session_id = 900020 AND student_id = 900001;
INSERT INTO tutoring_session (tutoring_session_id, tutor_id, subject_id, scheduled_start, duration_minutes, max_participants, status)
VALUES (900021, 900001, 900001, '2025-02-15 00:30+00', 60, 2, 'HELD');
INSERT INTO session_participant (tutoring_session_id, student_id, attendance_status) VALUES (900021, 900001, 'ATTENDED');
INSERT INTO check_result
SELECT 'A09', '50.00 | 60.00', string_agg(applied_hourly_rate_ghs::text, ' | ' ORDER BY tutoring_session_id)
FROM session_participant WHERE tutoring_session_id IN (900020, 900021);

-- A10 Correcting a rate leaves the billed amount alone
-- Expected: 60.00
UPDATE student_rate SET hourly_rate_ghs = 65 WHERE student_rate_id = 900002;
INSERT INTO check_result
SELECT 'A10', '60.00', applied_hourly_rate_ghs::text FROM session_participant WHERE tutoring_session_id = 900021;

-- Progress notes

-- A11 A note for a student who attended
-- Expected: 1
INSERT INTO progress_note (tutoring_session_id, student_id, note_text, recorded_by)
VALUES (900020, 900001, 'Fractions now solid', 900001);
INSERT INTO check_result
SELECT 'A11', '1', count(*)::text FROM progress_note WHERE tutoring_session_id = 900020;

-- Rescheduling

-- A12 A reschedule moves the session
-- Expected: 2030-04-01 11:00 UTC | 1
INSERT INTO tutoring_session (tutoring_session_id, tutor_id, subject_id, scheduled_start, duration_minutes)
VALUES (900030, 900001, 900001, '2030-04-01 10:00+00', 60);
INSERT INTO session_reschedule (tutoring_session_id, previous_start, previous_duration_minutes,
                                new_start, new_duration_minutes, requested_by_party, reason, rescheduled_by)
VALUES (900030, '2030-04-01 10:00+00', 60, '2030-04-01 11:00+00', 60, 'STUDENT_FAMILY', 'school trip', 900001);
INSERT INTO check_result
SELECT 'A12', '2030-04-01 11:00 UTC | 1',
       to_char(s.scheduled_start AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI') || ' UTC | ' || r.sequence_no
FROM tutoring_session s JOIN session_reschedule r USING (tutoring_session_id)
WHERE s.tutoring_session_id = 900030;

-- Guardians

-- A13 A primary guardian and a second guardian without an email
-- Expected: 2
INSERT INTO guardian (guardian_id, full_name, phone, email)
VALUES (900001, 'Mr Test', '0559990004', 'test.guardian@example.com'),
       (900002, 'Mrs Test', '0201110002', NULL);
INSERT INTO student_guardian (student_id, guardian_id, is_primary_contact)
VALUES (900001, 900001, true),
       (900001, 900002, false);
INSERT INTO check_result
SELECT 'A13', '2', count(*)::text FROM student_guardian WHERE student_id = 900001;

-- Audit log

-- A14 The rate correction is recorded
-- Expected: 60.00 | 65.00
INSERT INTO check_result
SELECT 'A14', '60.00 | 65.00',
       string_agg((before_state ->> 'hourly_rate_ghs') || ' | ' || (after_state ->> 'hourly_rate_ghs'), '; ')
FROM audit_log
WHERE entity_name = 'student_rate' AND action = 'UPDATE' AND changed_by = 900001;

-- A15 The reschedule's time change is recorded
-- Expected: 1
INSERT INTO check_result
SELECT 'A15', '1', count(*)::text
FROM audit_log
WHERE entity_name = 'tutoring_session' AND action = 'UPDATE'
  AND entity_key = '{"tutoring_session_id": 900030}'
  AND (after_state ->> 'scheduled_start')::timestamptz = '2030-04-01 11:00+00';

-- Names

-- A16 Ordinary names are accepted, including one with surrounding spaces
-- Expected: 2 | 1
WITH new_students AS (
    INSERT INTO student (full_name) VALUES ('Ama Owusu'), (' Kwame Asare ') RETURNING student_id
),
new_tutors AS (
    INSERT INTO tutor (full_name) VALUES ('Mr Ofori') RETURNING tutor_id
)
INSERT INTO check_result
SELECT 'A16', '2 | 1', (SELECT count(*) FROM new_students) || ' | ' || (SELECT count(*) FROM new_tutors);

-- Students

-- A17 One student back to back with two tutors, and in a slot freed by a cancellation
-- Expected: 3 (active bookings)
INSERT INTO tutoring_session (tutoring_session_id, tutor_id, subject_id, scheduled_start, duration_minutes)
VALUES (900050, 900001, 900001, '2031-01-06 09:00+00', 60),
       (900051, 900002, 900001, '2031-01-06 10:00+00', 60),
       (900052, 900002, 900001, '2031-01-06 12:00+00', 60);
INSERT INTO session_participant (tutoring_session_id, student_id) VALUES
    (900050, 900001), (900051, 900001), (900052, 900001);
UPDATE tutoring_session SET status = 'CANCELLED', cancelled_by = 900001, cancelled_at = now(), cancellation_party = 'CENTRE'
WHERE tutoring_session_id = 900052;
INSERT INTO tutoring_session (tutoring_session_id, tutor_id, subject_id, scheduled_start, duration_minutes)
VALUES (900053, 900001, 900001, '2031-01-06 12:00+00', 60);
INSERT INTO session_participant (tutoring_session_id, student_id) VALUES (900053, 900001);
INSERT INTO check_result
SELECT 'A17', '3', count(*)::text
FROM session_participant AS sp
JOIN tutoring_session AS ts ON ts.tutoring_session_id = sp.tutoring_session_id
WHERE sp.student_id = 900001 AND ts.status <> 'CANCELLED' AND ts.scheduled_start >= '2031-01-06';

-- A18 Staff user, tutor and subject changes are recorded
-- Expected: 2 | 3 | 2
INSERT INTO check_result
SELECT 'A18', '2 | 3 | 2',
       count(*) FILTER (WHERE entity_name = 'staff_user') || ' | ' ||
       count(*) FILTER (WHERE entity_name = 'tutor')      || ' | ' ||
       count(*) FILTER (WHERE entity_name = 'subject')
FROM audit_log
WHERE changed_by = 900001 AND entity_name IN ('staff_user', 'tutor', 'subject');

-- A19 Deactivating a booked student keeps the booking
-- Expected: false | BOOKED
INSERT INTO tutoring_session (tutoring_session_id, tutor_id, subject_id, scheduled_start, duration_minutes)
VALUES (900060, 4, 2, '2031-02-03 09:00+00', 60);
INSERT INTO session_participant (tutoring_session_id, student_id) VALUES (900060, 2);
UPDATE student SET is_active = false WHERE student_id = 2;
INSERT INTO check_result
SELECT 'A19', 'false | BOOKED', st.is_active || ' | ' || sp.attendance_status
FROM session_participant AS sp
JOIN student AS st ON st.student_id = sp.student_id
WHERE sp.tutoring_session_id = 900060;

-- Summary
-- Expected: 19 rows, then "19 of 19 checks passed"
SELECT test, expected, actual FROM check_result ORDER BY test;
SELECT count(*) || ' of 19 checks passed' AS result FROM check_result;

ROLLBACK;
