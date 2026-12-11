-- =====================================================================
-- Bright Path Tutoring Centre - schema tests
--
-- Run this whole file in pgAdmin (Query Tool on brightpath_tutoring)
-- after schema.sql. The result is one table: one row per test with
-- PASS or FAIL. All test data is undone at the end; nothing is kept.
-- =====================================================================

SET search_path TO brightpath, public;

-- check(test, statement, expected_error)
-- Runs the statement. Without expected_error it must succeed; with it, it
-- must fail with an error message that contains expected_error.
CREATE OR REPLACE FUNCTION pg_temp.check(test text, statement text, expected_error text DEFAULT NULL)
RETURNS text LANGUAGE plpgsql AS $$
DECLARE
    error_message text;
BEGIN
    BEGIN
        EXECUTE statement;
    EXCEPTION WHEN OTHERS THEN
        GET STACKED DIAGNOSTICS error_message = MESSAGE_TEXT;
    END;

    IF expected_error IS NULL AND error_message IS NULL THEN
        RETURN 'PASS|' || test || '|accepted';
    ELSIF expected_error IS NULL THEN
        RETURN 'FAIL|' || test || '|expected success, got: ' || error_message;
    ELSIF error_message IS NULL THEN
        RETURN 'FAIL|' || test || '|expected an error, but it was accepted';
    ELSIF position(expected_error IN error_message) > 0 THEN
        RETURN 'PASS|' || test || '|rejected: ' || error_message;
    ELSE
        RETURN 'FAIL|' || test || '|wrong error: ' || error_message;
    END IF;
END $$;

-- is_true(test, condition): the condition must be true.
CREATE OR REPLACE FUNCTION pg_temp.is_true(test text, condition text)
RETURNS text LANGUAGE plpgsql AS $$
DECLARE
    ok boolean;
BEGIN
    EXECUTE 'SELECT (' || condition || ')' INTO ok;
    RETURN CASE WHEN ok THEN 'PASS|' ELSE 'FAIL|' END || test || '|' || coalesce(ok::text, 'null');
END $$;

CREATE TEMP TABLE IF NOT EXISTS test_result (test_no int, result text, test text, detail text);
TRUNCATE test_result;

DO $$
DECLARE
    r text[] := '{}';   -- one entry per test
BEGIN
    -- Everything inside this block is undone at the end (see the bottom).
    BEGIN

    -- -----------------------------------------------------------------
    -- Structure
    -- -----------------------------------------------------------------
    r := r || pg_temp.is_true('13 tables exist in schema brightpath',
        $q$(SELECT count(*) = 13 FROM information_schema.tables
            WHERE table_schema = 'brightpath' AND table_type = 'BASE TABLE')$q$);
    r := r || pg_temp.is_true('every date/time column is timestamptz or date',
        $q$NOT EXISTS (SELECT 1 FROM information_schema.columns
            WHERE table_schema = 'brightpath'
              AND data_type IN ('timestamp without time zone', 'time without time zone', 'time with time zone'))$q$);
    r := r || pg_temp.is_true('no cascading deletes except on student_guardian',
        $q$NOT EXISTS (SELECT 1 FROM pg_constraint
            WHERE contype = 'f' AND confdeltype = 'c'
              AND connamespace = 'brightpath'::regnamespace
              AND conrelid <> 'brightpath.student_guardian'::regclass)$q$);
    r := r || pg_temp.is_true('double-booking constraint exists',
        $q$EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'tutoring_session_no_tutor_overlap' AND contype = 'x')$q$);

    -- -----------------------------------------------------------------
    -- Test data
    -- -----------------------------------------------------------------
    INSERT INTO staff_user (staff_user_id, username, full_name, role) VALUES
        (900001, 'test.manager', 'Test Manager', 'MANAGER');
    PERFORM set_config('brightpath.staff_user_id', '900001', true);

    INSERT INTO tutor (tutor_id, full_name) VALUES (900001, 'Tutor A'), (900002, 'Tutor B');
    INSERT INTO subject (subject_id, subject_name) VALUES (900001, 'Test Maths'), (900002, 'Test Science');
    INSERT INTO tutor_subject VALUES
        (900001, 900001, 'CONFIRMED', 900001, now()),
        (900001, 900002, 'UNVERIFIED', NULL, NULL),
        (900002, 900001, 'CONFIRMED', 900001, now());
    INSERT INTO student (student_id, full_name) VALUES
        (900001, 'Student One'), (900002, 'Student Two'), (900003, 'Student Three'), (900004, 'Student No Rate');
    INSERT INTO student_rate (student_rate_id, student_id, effective_from, hourly_rate_ghs, authorized_by) VALUES
        (900001, 900001, '2025-02-01', 50, 900001),
        (900002, 900001, '2025-02-15', 60, 900001),
        (900003, 900002, '2025-02-01', 80, 900001),
        (900004, 900003, '2025-02-01', 70, 900001);

    -- -----------------------------------------------------------------
    -- Tutor double-booking
    -- -----------------------------------------------------------------
    r := r || pg_temp.check('book Tutor A 15:00-16:00',
        $q$INSERT INTO tutoring_session (tutoring_session_id, tutor_id, subject_id, scheduled_start, duration_minutes)
           VALUES (900001, 900001, 900001, '2030-03-04 15:00+00', 60)$q$);
    r := r || pg_temp.check('back-to-back 16:00-17:00 for Tutor A is accepted',
        $q$INSERT INTO tutoring_session (tutoring_session_id, tutor_id, subject_id, scheduled_start, duration_minutes)
           VALUES (900002, 900001, 900001, '2030-03-04 16:00+00', 60)$q$);
    r := r || pg_temp.check('overlapping 15:30 booking for Tutor A is rejected',
        $q$INSERT INTO tutoring_session (tutor_id, subject_id, scheduled_start, duration_minutes)
           VALUES (900001, 900001, '2030-03-04 15:30+00', 60)$q$, 'tutoring_session_no_tutor_overlap');
    r := r || pg_temp.check('same start time for Tutor A is rejected',
        $q$INSERT INTO tutoring_session (tutor_id, subject_id, scheduled_start, duration_minutes)
           VALUES (900001, 900001, '2030-03-04 15:00+00', 30)$q$, 'tutoring_session_no_tutor_overlap');
    r := r || pg_temp.check('a booking covering both sessions is rejected',
        $q$INSERT INTO tutoring_session (tutor_id, subject_id, scheduled_start, duration_minutes)
           VALUES (900001, 900001, '2030-03-04 14:30+00', 180)$q$, 'tutoring_session_no_tutor_overlap');
    r := r || pg_temp.check('the same time written in another time zone is still rejected',
        $q$INSERT INTO tutoring_session (tutor_id, subject_id, scheduled_start, duration_minutes)
           VALUES (900001, 900001, '2030-03-04 16:30+01', 60)$q$, 'tutoring_session_no_tutor_overlap');
    r := r || pg_temp.check('Tutor B at the same time is accepted',
        $q$INSERT INTO tutoring_session (tutoring_session_id, tutor_id, subject_id, scheduled_start, duration_minutes)
           VALUES (900003, 900002, 900001, '2030-03-04 15:00+00', 60)$q$);
    r := r || pg_temp.check('cancel the 15:00 session',
        $q$UPDATE tutoring_session SET status = 'CANCELLED', cancelled_by = 900001, cancelled_at = now(), cancellation_party = 'CENTRE'
           WHERE tutoring_session_id = 900001$q$);
    r := r || pg_temp.check('a cancelled session frees the time: rebooking 15:00 is accepted',
        $q$INSERT INTO tutoring_session (tutoring_session_id, tutor_id, subject_id, scheduled_start, duration_minutes)
           VALUES (900004, 900001, 900001, '2030-03-04 15:00+00', 60)$q$);
    r := r || pg_temp.check('un-cancelling into the now-taken time is rejected',
        $q$UPDATE tutoring_session SET status = 'SCHEDULED', cancelled_by = NULL, cancelled_at = NULL, cancellation_party = NULL
           WHERE tutoring_session_id = 900001$q$, 'tutoring_session_no_tutor_overlap');

    -- -----------------------------------------------------------------
    -- Session checks
    -- -----------------------------------------------------------------
    r := r || pg_temp.check('zero duration is rejected',
        $q$INSERT INTO tutoring_session (tutor_id, subject_id, scheduled_start, duration_minutes)
           VALUES (900002, 900001, '2030-05-01 09:00+00', 0)$q$, 'tutoring_session_duration_minutes_check');
    r := r || pg_temp.check('unknown status is rejected',
        $q$INSERT INTO tutoring_session (tutor_id, subject_id, scheduled_start, duration_minutes, status)
           VALUES (900002, 900001, '2030-05-01 09:00+00', 60, 'COMPLETED')$q$, 'tutoring_session_status_check');
    r := r || pg_temp.check('CANCELLED without who/when/party is rejected',
        $q$INSERT INTO tutoring_session (tutor_id, subject_id, scheduled_start, duration_minutes, status)
           VALUES (900002, 900001, '2030-05-01 09:00+00', 60, 'CANCELLED')$q$, 'tutoring_session_cancellation_check');
    r := r || pg_temp.check('capacity 0 is rejected',
        $q$INSERT INTO tutoring_session (tutor_id, subject_id, scheduled_start, duration_minutes, max_participants)
           VALUES (900002, 900001, '2030-05-01 09:00+00', 60, 0)$q$, 'tutoring_session_max_participants_check');

    -- -----------------------------------------------------------------
    -- Tutor qualifications
    -- -----------------------------------------------------------------
    r := r || pg_temp.check('a tutor with no record for the subject cannot be booked',
        $q$INSERT INTO tutoring_session (tutor_id, subject_id, scheduled_start, duration_minutes)
           VALUES (900002, 900002, '2030-05-02 09:00+00', 60)$q$, 'tutoring_session_tutor_id_subject_id_fkey');
    r := r || pg_temp.check('a new booking on an UNVERIFIED qualification is rejected',
        $q$INSERT INTO tutoring_session (tutor_id, subject_id, scheduled_start, duration_minutes)
           VALUES (900001, 900002, '2030-05-02 09:00+00', 60)$q$, 'is not confirmed for subject');
    PERFORM set_config('brightpath.legacy_import', 'on', true);
    r := r || pg_temp.check('the legacy import may load a session on an UNVERIFIED qualification',
        $q$INSERT INTO tutoring_session (tutor_id, subject_id, scheduled_start, duration_minutes)
           VALUES (900001, 900002, '2030-05-02 09:00+00', 60)$q$);
    PERFORM set_config('brightpath.legacy_import', '', true);
    r := r || pg_temp.check('CONFIRMED without who/when is rejected',
        $q$UPDATE tutor_subject SET qualification_status = 'CONFIRMED' WHERE tutor_id = 900001 AND subject_id = 900002$q$,
        'tutor_subject_confirmation_check');
    r := r || pg_temp.check('deleting a qualification that sessions use is rejected',
        $q$DELETE FROM tutor_subject WHERE tutor_id = 900001 AND subject_id = 900001$q$, 'foreign key constraint');

    -- -----------------------------------------------------------------
    -- Rates
    -- -----------------------------------------------------------------
    r := r || pg_temp.check('rate of 0 is rejected',
        $q$INSERT INTO student_rate (student_id, effective_from, hourly_rate_ghs, authorized_by)
           VALUES (900002, '2025-03-01', 0, 900001)$q$, 'student_rate_hourly_rate_ghs_check');
    r := r || pg_temp.check('negative rate is rejected',
        $q$INSERT INTO student_rate (student_id, effective_from, hourly_rate_ghs, authorized_by)
           VALUES (900002, '2025-03-01', -10, 900001)$q$, 'student_rate_hourly_rate_ghs_check');
    r := r || pg_temp.check('two rates for one student on the same date is rejected',
        $q$INSERT INTO student_rate (student_id, effective_from, hourly_rate_ghs, authorized_by)
           VALUES (900001, '2025-02-15', 65, 900001)$q$, 'student_rate_one_per_day');
    r := r || pg_temp.check('the same date for a different student is accepted',
        $q$INSERT INTO student_rate (student_id, effective_from, hourly_rate_ghs, authorized_by)
           VALUES (900002, '2025-02-15', 85, 900001)$q$);
    r := r || pg_temp.check('a rate without an authorising staff user is rejected',
        $q$INSERT INTO student_rate (student_id, effective_from, hourly_rate_ghs, authorized_by)
           VALUES (900003, '2025-03-01', 75, NULL)$q$, 'authorized_by');

    -- -----------------------------------------------------------------
    -- Group capacity (session 900010 has 2 places)
    -- -----------------------------------------------------------------
    r := r || pg_temp.check('create a group session with 2 places',
        $q$INSERT INTO tutoring_session (tutoring_session_id, tutor_id, subject_id, scheduled_start, duration_minutes, max_participants)
           VALUES (900010, 900002, 900001, '2030-03-05 10:00+00', 60, 2)$q$);
    r := r || pg_temp.check('first student joins',
        $q$INSERT INTO session_participant (tutoring_session_id, student_id) VALUES (900010, 900001)$q$);
    r := r || pg_temp.check('second student joins',
        $q$INSERT INTO session_participant (tutoring_session_id, student_id) VALUES (900010, 900002)$q$);
    r := r || pg_temp.check('third student is rejected: session full',
        $q$INSERT INTO session_participant (tutoring_session_id, student_id) VALUES (900010, 900003)$q$, 'is full');
    r := r || pg_temp.check('the same student twice is rejected',
        $q$INSERT INTO session_participant (tutoring_session_id, student_id) VALUES (900010, 900001)$q$,
        'session_participant_pkey');
    r := r || pg_temp.check('second student withdraws',
        $q$UPDATE session_participant SET attendance_status = 'WITHDRAWN', withdrawn_at = now()
           WHERE tutoring_session_id = 900010 AND student_id = 900002$q$);
    r := r || pg_temp.check('the freed place is taken by the third student',
        $q$INSERT INTO session_participant (tutoring_session_id, student_id) VALUES (900010, 900003)$q$);
    r := r || pg_temp.check('bringing back the withdrawn student is rejected: session full',
        $q$UPDATE session_participant SET attendance_status = 'BOOKED', withdrawn_at = NULL
           WHERE tutoring_session_id = 900010 AND student_id = 900002$q$, 'is full');
    r := r || pg_temp.check('lowering capacity below the booked students is rejected',
        $q$UPDATE tutoring_session SET max_participants = 1 WHERE tutoring_session_id = 900010$q$,
        'capacity cannot be lowered');
    r := r || pg_temp.check('raising capacity to 3 is accepted',
        $q$UPDATE tutoring_session SET max_participants = 3 WHERE tutoring_session_id = 900010$q$);
    r := r || pg_temp.check('now the withdrawn student can come back',
        $q$UPDATE session_participant SET attendance_status = 'BOOKED', withdrawn_at = NULL
           WHERE tutoring_session_id = 900010 AND student_id = 900002$q$);
    r := r || pg_temp.check('a one-to-one session takes one student',
        $q$INSERT INTO session_participant (tutoring_session_id, student_id) VALUES (900002, 900001)$q$);
    r := r || pg_temp.check('a second student in a one-to-one session is rejected',
        $q$INSERT INTO session_participant (tutoring_session_id, student_id) VALUES (900002, 900002)$q$, 'is full');
    r := r || pg_temp.check('WITHDRAWN without withdrawn_at is rejected',
        $q$UPDATE session_participant SET attendance_status = 'WITHDRAWN'
           WHERE tutoring_session_id = 900010 AND student_id = 900003$q$, 'session_participant_withdrawal_check');

    -- -----------------------------------------------------------------
    -- Attendance and billed rates
    -- Session 900020 is on 14 Feb 2025 (rate 50); 900021 is on 15 Feb 2025 (rate 60).
    -- -----------------------------------------------------------------
    r := r || pg_temp.check('ATTENDED on a session that is still SCHEDULED is rejected',
        $q$UPDATE session_participant SET attendance_status = 'ATTENDED'
           WHERE tutoring_session_id = 900010 AND student_id = 900001$q$, 'only be recorded for a HELD session');
    r := r || pg_temp.check('create session 900020 (14 Feb 2025, 23:30)',
        $q$INSERT INTO tutoring_session (tutoring_session_id, tutor_id, subject_id, scheduled_start, duration_minutes, max_participants)
           VALUES (900020, 900001, 900001, '2025-02-14 23:30+00', 60, 2)$q$);
    r := r || pg_temp.check('Student One joins 900020',
        $q$INSERT INTO session_participant (tutoring_session_id, student_id) VALUES (900020, 900001)$q$);
    r := r || pg_temp.check('session 900020 is held',
        $q$UPDATE tutoring_session SET status = 'HELD' WHERE tutoring_session_id = 900020$q$);
    r := r || pg_temp.check('Student One attended 900020',
        $q$UPDATE session_participant SET attendance_status = 'ATTENDED'
           WHERE tutoring_session_id = 900020 AND student_id = 900001$q$);
    r := r || pg_temp.is_true('900020 is billed at the 14 Feb rate (GHS 50)',
        $q$(SELECT applied_hourly_rate_ghs = 50 FROM session_participant
            WHERE tutoring_session_id = 900020 AND student_id = 900001)$q$);
    r := r || pg_temp.check('create session 900021 as HELD (15 Feb 2025, 00:30)',
        $q$INSERT INTO tutoring_session (tutoring_session_id, tutor_id, subject_id, scheduled_start, duration_minutes, max_participants, status)
           VALUES (900021, 900001, 900001, '2025-02-15 00:30+00', 60, 2, 'HELD')$q$);
    r := r || pg_temp.check('Student One added as ATTENDED to 900021',
        $q$INSERT INTO session_participant (tutoring_session_id, student_id, attendance_status) VALUES (900021, 900001, 'ATTENDED')$q$);
    r := r || pg_temp.is_true('900021 is billed at the 15 Feb rate (GHS 60)',
        $q$(SELECT applied_hourly_rate_ghs = 60 FROM session_participant
            WHERE tutoring_session_id = 900021 AND student_id = 900001)$q$);
    r := r || pg_temp.check('correct the GHS 60 rate to 65',
        $q$UPDATE student_rate SET hourly_rate_ghs = 65 WHERE student_rate_id = 900002$q$);
    r := r || pg_temp.is_true('the correction does not change what was billed (still GHS 60)',
        $q$(SELECT applied_hourly_rate_ghs = 60 FROM session_participant
            WHERE tutoring_session_id = 900021 AND student_id = 900001)$q$);
    r := r || pg_temp.check('changing a billed amount directly is rejected',
        $q$UPDATE session_participant SET applied_hourly_rate_ghs = 65
           WHERE tutoring_session_id = 900021 AND student_id = 900001$q$, 'cannot be changed');
    r := r || pg_temp.check('billing at a different rate than the one in force is rejected',
        $q$INSERT INTO session_participant (tutoring_session_id, student_id, attendance_status, applied_hourly_rate_ghs)
           VALUES (900021, 900002, 'ATTENDED', 10)$q$, 'must be the rate in force');
    r := r || pg_temp.check('ATTENDED for a student with no rate is rejected',
        $q$INSERT INTO session_participant (tutoring_session_id, student_id, attendance_status)
           VALUES (900021, 900004, 'ATTENDED')$q$, 'has no rate in force');
    r := r || pg_temp.check('a NO_SHOW with a billed rate is rejected',
        $q$INSERT INTO session_participant (tutoring_session_id, student_id, attendance_status, applied_hourly_rate_ghs)
           VALUES (900021, 900002, 'NO_SHOW', 80)$q$, 'session_participant_billing_check');
    r := r || pg_temp.check('deleting a rate is rejected',
        $q$DELETE FROM student_rate WHERE student_rate_id = 900001$q$, 'rates are never deleted');
    r := r || pg_temp.check('a HELD session with attendance cannot go back to SCHEDULED',
        $q$UPDATE tutoring_session SET status = 'SCHEDULED' WHERE tutoring_session_id = 900020$q$, 'must stay HELD');
    EXECUTE 'SET CONSTRAINTS held_session_has_participant IMMEDIATE';
    r := r || pg_temp.check('a HELD session with no students is rejected',
        $q$INSERT INTO tutoring_session (tutor_id, subject_id, scheduled_start, duration_minutes, status)
           VALUES (900002, 900001, '2025-02-20 09:00+00', 60, 'HELD')$q$, 'has no participants');
    EXECUTE 'SET CONSTRAINTS held_session_has_participant DEFERRED';

    -- -----------------------------------------------------------------
    -- Progress notes
    -- -----------------------------------------------------------------
    r := r || pg_temp.check('a note for a student not in the session is rejected',
        $q$INSERT INTO progress_note (tutoring_session_id, student_id, note_text, recorded_by)
           VALUES (900020, 900002, 'Good work', 900001)$q$, 'foreign key constraint');
    r := r || pg_temp.check('Student Two joins 900020 as a no-show',
        $q$INSERT INTO session_participant (tutoring_session_id, student_id, attendance_status) VALUES (900020, 900002, 'NO_SHOW')$q$);
    r := r || pg_temp.check('a note for a no-show is rejected',
        $q$INSERT INTO progress_note (tutoring_session_id, student_id, note_text, recorded_by)
           VALUES (900020, 900002, 'Did not attend', 900001)$q$, 'only for a student who ATTENDED');
    r := r || pg_temp.check('a note for a student who attended is accepted',
        $q$INSERT INTO progress_note (tutoring_session_id, student_id, note_text, recorded_by)
           VALUES (900020, 900001, 'Fractions now solid', 900001)$q$);
    r := r || pg_temp.check('an empty note is rejected',
        $q$INSERT INTO progress_note (tutoring_session_id, student_id, note_text, recorded_by)
           VALUES (900020, 900001, '   ', 900001)$q$, 'progress_note_note_text_check');
    r := r || pg_temp.check('a student with notes cannot be changed to NO_SHOW',
        $q$UPDATE session_participant SET attendance_status = 'NO_SHOW'
           WHERE tutoring_session_id = 900020 AND student_id = 900001$q$, 'must stay ATTENDED');

    -- -----------------------------------------------------------------
    -- Rescheduling (session 900030 starts at 10:00)
    -- -----------------------------------------------------------------
    r := r || pg_temp.check('create session 900030 (1 Apr 2030, 10:00)',
        $q$INSERT INTO tutoring_session (tutoring_session_id, tutor_id, subject_id, scheduled_start, duration_minutes)
           VALUES (900030, 900001, 900001, '2030-04-01 10:00+00', 60)$q$);
    r := r || pg_temp.check('a reschedule that does not start from the current time is rejected',
        $q$INSERT INTO session_reschedule (tutoring_session_id, previous_start, previous_duration_minutes,
               new_start, new_duration_minutes, requested_by_party, rescheduled_by)
           VALUES (900030, '2030-04-01 09:00+00', 60, '2030-04-01 11:00+00', 60, 'STUDENT_FAMILY', 900001)$q$,
        'must start from the session''s current time');
    r := r || pg_temp.check('reschedule 10:00 -> 11:00 is accepted',
        $q$INSERT INTO session_reschedule (tutoring_session_id, previous_start, previous_duration_minutes,
               new_start, new_duration_minutes, requested_by_party, reason, rescheduled_by)
           VALUES (900030, '2030-04-01 10:00+00', 60, '2030-04-01 11:00+00', 60, 'STUDENT_FAMILY', 'school trip', 900001)$q$);
    r := r || pg_temp.is_true('the session moved to 11:00 and the reschedule is number 1',
        $q$(SELECT s.scheduled_start = '2030-04-01 11:00+00' AND r.sequence_no = 1
            FROM tutoring_session s JOIN session_reschedule r USING (tutoring_session_id)
            WHERE s.tutoring_session_id = 900030)$q$);
    r := r || pg_temp.check('rescheduling onto another session of the same tutor is rejected',
        $q$INSERT INTO session_reschedule (tutoring_session_id, previous_start, previous_duration_minutes,
               new_start, new_duration_minutes, requested_by_party, rescheduled_by)
           VALUES (900030, '2030-04-01 11:00+00', 60, '2030-03-04 16:00+00', 60, 'CENTRE', 900001)$q$,
        'tutoring_session_no_tutor_overlap');
    r := r || pg_temp.check('a reschedule with the wrong number is rejected',
        $q$INSERT INTO session_reschedule (tutoring_session_id, sequence_no, previous_start, previous_duration_minutes,
               new_start, new_duration_minutes, requested_by_party, rescheduled_by)
           VALUES (900030, 5, '2030-04-01 11:00+00', 60, '2030-04-01 12:00+00', 60, 'CENTRE', 900001)$q$,
        'must be number');
    r := r || pg_temp.check('a reschedule to the same time is rejected',
        $q$INSERT INTO session_reschedule (tutoring_session_id, previous_start, previous_duration_minutes,
               new_start, new_duration_minutes, requested_by_party, rescheduled_by)
           VALUES (900030, '2030-04-01 11:00+00', 60, '2030-04-01 11:00+00', 60, 'CENTRE', 900001)$q$,
        'session_reschedule_must_change_check');
    r := r || pg_temp.check('changing the time directly (not through a reschedule) is rejected',
        $q$UPDATE tutoring_session SET scheduled_start = '2030-04-01 13:00+00' WHERE tutoring_session_id = 900030$q$,
        'session_reschedule row');
    r := r || pg_temp.check('rescheduling a HELD session is rejected',
        $q$INSERT INTO session_reschedule (tutoring_session_id, previous_start, previous_duration_minutes,
               new_start, new_duration_minutes, requested_by_party, rescheduled_by)
           VALUES (900020, '2025-02-14 23:30+00', 60, '2025-02-16 10:00+00', 60, 'CENTRE', 900001)$q$,
        'cannot be rescheduled');
    r := r || pg_temp.check('editing a reschedule is rejected',
        $q$UPDATE session_reschedule SET reason = 'edited' WHERE tutoring_session_id = 900030$q$,
        'reschedule history cannot be changed');
    r := r || pg_temp.check('deleting a reschedule is rejected',
        $q$DELETE FROM session_reschedule WHERE tutoring_session_id = 900030$q$, 'reschedule history cannot be changed');

    -- -----------------------------------------------------------------
    -- Deleting history
    -- -----------------------------------------------------------------
    r := r || pg_temp.check('deleting a session is rejected',
        $q$DELETE FROM tutoring_session WHERE tutoring_session_id = 900004$q$, 'sessions are cancelled, never deleted');
    r := r || pg_temp.check('deleting a student with history is rejected',
        $q$DELETE FROM student WHERE student_id = 900001$q$, 'foreign key constraint');
    r := r || pg_temp.check('deleting an attended student from a session is rejected',
        $q$DELETE FROM session_participant WHERE tutoring_session_id = 900021 AND student_id = 900001$q$,
        'set it to WITHDRAWN instead');
    r := r || pg_temp.check('removing a booking mistake (BOOKED, session still SCHEDULED) is accepted',
        $q$DELETE FROM session_participant WHERE tutoring_session_id = 900010 AND student_id = 900003$q$);
    r := r || pg_temp.check('deleting a staff user who appears in the history is rejected',
        $q$DELETE FROM staff_user WHERE staff_user_id = 900001$q$, 'foreign key constraint');

    -- -----------------------------------------------------------------
    -- Guardians, subjects, staff
    -- -----------------------------------------------------------------
    r := r || pg_temp.check('add a guardian with email tetteh.g@example.com',
        $q$INSERT INTO guardian (guardian_id, full_name, phone, email)
           VALUES (900001, 'Mr Test', '0559990004', 'tetteh.g@example.com')$q$);
    r := r || pg_temp.check('the same email in capitals is rejected',
        $q$INSERT INTO guardian (full_name, email) VALUES ('Mr Test Again', 'TETTEH.G@example.com')$q$,
        'guardian_email_unique');
    r := r || pg_temp.check('make the guardian Student One''s primary contact',
        $q$INSERT INTO student_guardian (student_id, guardian_id, is_primary_contact) VALUES (900001, 900001, true)$q$);
    r := r || pg_temp.check('add a second guardian without an email',
        $q$INSERT INTO guardian (guardian_id, full_name, phone) VALUES (900002, 'Mrs Test', '0201110002')$q$);
    r := r || pg_temp.check('a second primary contact for Student One is rejected',
        $q$INSERT INTO student_guardian (student_id, guardian_id, is_primary_contact) VALUES (900001, 900002, true)$q$,
        'student_guardian_one_primary');
    r := r || pg_temp.check('a subject name differing only in capitals is rejected',
        $q$INSERT INTO subject (subject_name) VALUES ('TEST MATHS')$q$, 'subject_name_unique');
    r := r || pg_temp.check('an unknown staff role is rejected',
        $q$INSERT INTO staff_user (username, full_name, role) VALUES ('x', 'X', 'OWNER')$q$, 'staff_user_role_check');

    -- -----------------------------------------------------------------
    -- Audit log
    -- -----------------------------------------------------------------
    r := r || pg_temp.is_true('the rate correction is in the audit log (60 before, 65 after)',
        $q$EXISTS (SELECT 1 FROM audit_log
            WHERE entity_name = 'student_rate' AND action = 'UPDATE' AND changed_by = 900001
              AND (before_state ->> 'hourly_rate_ghs')::numeric = 60
              AND (after_state  ->> 'hourly_rate_ghs')::numeric = 65)$q$);
    r := r || pg_temp.is_true('the reschedule''s time change is in the audit log',
        $q$EXISTS (SELECT 1 FROM audit_log
            WHERE entity_name = 'tutoring_session' AND action = 'UPDATE'
              AND entity_key = '{"tutoring_session_id": 900030}'
              AND (after_state ->> 'scheduled_start')::timestamptz = '2030-04-01 11:00+00')$q$);
    r := r || pg_temp.check('editing the audit log is rejected',
        $q$UPDATE audit_log SET changed_by = 900001$q$, 'the audit log cannot be changed');
    r := r || pg_temp.check('deleting from the audit log is rejected',
        $q$DELETE FROM audit_log$q$, 'the audit log cannot be changed');
    r := r || pg_temp.check('truncating the audit log is rejected',
        $q$TRUNCATE audit_log$q$, 'the audit log cannot be changed');
    PERFORM set_config('brightpath.staff_user_id', '', true);
    r := r || pg_temp.check('a change without a staff user is rejected',
        $q$INSERT INTO student (full_name) VALUES ('Anonymous')$q$, 'no staff user given');

    -- Undo all the test data.
    RAISE EXCEPTION USING ERRCODE = 'BP000';
    EXCEPTION WHEN SQLSTATE 'BP000' THEN
        NULL;
    END;

    INSERT INTO test_result
    SELECT n, split_part(line, '|', 1), split_part(line, '|', 2), split_part(line, '|', 3)
    FROM unnest(r) WITH ORDINALITY AS t(line, n);

    -- One more row: the test data really is gone.
    INSERT INTO test_result
    SELECT count(*) + 1,
           CASE WHEN NOT EXISTS (SELECT 1 FROM student WHERE student_id >= 900001)
                 AND NOT EXISTS (SELECT 1 FROM staff_user WHERE staff_user_id >= 900001)
                 AND NOT EXISTS (SELECT 1 FROM audit_log WHERE changed_by >= 900001)
                THEN 'PASS' ELSE 'FAIL' END,
           'no test data is left behind', 'no rows with test ids (900001 and up) remain'
    FROM test_result;
END $$;

SELECT test_no, result, test, detail
FROM test_result
ORDER BY result = 'PASS', test_no;   -- any FAIL rows are listed first
