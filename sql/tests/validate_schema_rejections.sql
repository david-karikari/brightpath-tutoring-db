-- Bright Path Tutoring Centre - schema tests: refused actions

-- Double booking

-- R01 A booking that overlaps session 39
-- Expected error: tutoring_session_no_tutor_overlap
BEGIN;
SET LOCAL search_path TO brightpath;
SET LOCAL brightpath.staff_user_id = '2';
INSERT INTO tutoring_session (tutor_id, subject_id, scheduled_start, duration_minutes)
VALUES (1, 3, '2025-02-25 13:30 Africa/Accra', 60);
ROLLBACK;

-- R02 The same start time as session 39 (the excluded session 40)
-- Expected error: tutoring_session_no_tutor_overlap
BEGIN;
SET LOCAL search_path TO brightpath;
SET LOCAL brightpath.staff_user_id = '2';
INSERT INTO tutoring_session (tutor_id, subject_id, scheduled_start, duration_minutes)
VALUES (1, 3, '2025-02-25 13:00 Africa/Accra', 60);
ROLLBACK;

-- R03 A booking that covers the whole of session 39
-- Expected error: tutoring_session_no_tutor_overlap
BEGIN;
SET LOCAL search_path TO brightpath;
SET LOCAL brightpath.staff_user_id = '2';
INSERT INTO tutoring_session (tutor_id, subject_id, scheduled_start, duration_minutes)
VALUES (1, 3, '2025-02-25 12:30 Africa/Accra', 120);
ROLLBACK;

-- R04 The same time written in another time zone (14:30 at UTC+1 = 13:30 in Accra)
-- Expected error: tutoring_session_no_tutor_overlap
BEGIN;
SET LOCAL search_path TO brightpath;
SET LOCAL brightpath.staff_user_id = '2';
INSERT INTO tutoring_session (tutor_id, subject_id, scheduled_start, duration_minutes)
VALUES (1, 3, '2025-02-25 14:30+01', 60);
ROLLBACK;

-- R05 Un-cancelling a session whose time has been booked again
-- Expected error: tutoring_session_no_tutor_overlap
BEGIN;
SET LOCAL search_path TO brightpath;
SET LOCAL brightpath.staff_user_id = '2';
INSERT INTO tutoring_session (tutor_id, subject_id, scheduled_start, duration_minutes)
VALUES (3, 1, '2025-02-11 14:00 Africa/Accra', 60);
UPDATE tutoring_session SET status = 'SCHEDULED', cancelled_by = NULL, cancelled_at = NULL, cancellation_party = NULL
WHERE tutoring_session_id = 34;
ROLLBACK;

-- Session values

-- R06 A session of 0 minutes
-- Expected error: tutoring_session_duration_minutes_check
BEGIN;
SET LOCAL search_path TO brightpath;
SET LOCAL brightpath.staff_user_id = '2';
INSERT INTO tutoring_session (tutor_id, subject_id, scheduled_start, duration_minutes)
VALUES (4, 2, '2030-05-01 09:00+00', 0);
ROLLBACK;

-- R07 An unknown status (the legacy word COMPLETED)
-- Expected error: tutoring_session_status_check
BEGIN;
SET LOCAL search_path TO brightpath;
SET LOCAL brightpath.staff_user_id = '2';
INSERT INTO tutoring_session (tutor_id, subject_id, scheduled_start, duration_minutes, status)
VALUES (4, 2, '2030-05-01 09:00+00', 60, 'COMPLETED');
ROLLBACK;

-- R08 CANCELLED without who, when and which party
-- Expected error: tutoring_session_cancellation_check
BEGIN;
SET LOCAL search_path TO brightpath;
SET LOCAL brightpath.staff_user_id = '2';
INSERT INTO tutoring_session (tutor_id, subject_id, scheduled_start, duration_minutes, status)
VALUES (4, 2, '2030-05-01 09:00+00', 60, 'CANCELLED');
ROLLBACK;

-- R09 A session with 0 places
-- Expected error: tutoring_session_max_participants_check
BEGIN;
SET LOCAL search_path TO brightpath;
SET LOCAL brightpath.staff_user_id = '2';
INSERT INTO tutoring_session (tutor_id, subject_id, scheduled_start, duration_minutes, max_participants)
VALUES (4, 2, '2030-05-01 09:00+00', 60, 0);
ROLLBACK;

-- Tutor qualifications

-- R10 Ms Owusu has no record for Maths
-- Expected error: tutoring_session_tutor_id_subject_id_fkey
BEGIN;
SET LOCAL search_path TO brightpath;
SET LOCAL brightpath.staff_user_id = '2';
INSERT INTO tutoring_session (tutor_id, subject_id, scheduled_start, duration_minutes)
VALUES (4, 3, '2030-05-02 09:00+00', 60);
ROLLBACK;

-- R11 A new booking on an UNVERIFIED qualification (Mr Adjei, English)
-- Expected error: is not confirmed for subject
BEGIN;
SET LOCAL search_path TO brightpath;
SET LOCAL brightpath.staff_user_id = '2';
INSERT INTO tutoring_session (tutor_id, subject_id, scheduled_start, duration_minutes)
VALUES (1, 1, '2030-05-02 09:00+00', 60);
ROLLBACK;

-- R12 Confirming a qualification without saying who confirmed it and when
-- Expected error: tutor_subject_confirmation_check
BEGIN;
SET LOCAL search_path TO brightpath;
SET LOCAL brightpath.staff_user_id = '2';
UPDATE tutor_subject SET qualification_status = 'CONFIRMED' WHERE tutor_id = 1 AND subject_id = 1;
ROLLBACK;

-- R13 Deleting a qualification that sessions use (Mr Adjei, Maths)
-- Expected error: foreign key constraint
BEGIN;
SET LOCAL search_path TO brightpath;
SET LOCAL brightpath.staff_user_id = '2';
DELETE FROM tutor_subject WHERE tutor_id = 1 AND subject_id = 3;
ROLLBACK;

-- Rates

-- R14 A rate of 0
-- Expected error: student_rate_hourly_rate_ghs_check
BEGIN;
SET LOCAL search_path TO brightpath;
SET LOCAL brightpath.staff_user_id = '2';
INSERT INTO student_rate (student_id, effective_from, hourly_rate_ghs, authorized_by)
VALUES (1, '2025-03-01', 0, 2);
ROLLBACK;

-- R15 A negative rate
-- Expected error: student_rate_hourly_rate_ghs_check
BEGIN;
SET LOCAL search_path TO brightpath;
SET LOCAL brightpath.staff_user_id = '2';
INSERT INTO student_rate (student_id, effective_from, hourly_rate_ghs, authorized_by)
VALUES (1, '2025-03-01', -10, 2);
ROLLBACK;

-- R16 A second rate for Kojo Mensah on 15 Feb 2025 (he already has 70 from that day)
-- Expected error: student_rate_one_per_day
BEGIN;
SET LOCAL search_path TO brightpath;
SET LOCAL brightpath.staff_user_id = '2';
INSERT INTO student_rate (student_id, effective_from, hourly_rate_ghs, authorized_by)
VALUES (3, '2025-02-15', 65, 2);
ROLLBACK;

-- R17 A rate with no staff user authorising it
-- Expected error: authorized_by
BEGIN;
SET LOCAL search_path TO brightpath;
SET LOCAL brightpath.staff_user_id = '2';
INSERT INTO student_rate (student_id, effective_from, hourly_rate_ghs, authorized_by)
VALUES (1, '2025-03-01', 75, NULL);
ROLLBACK;

-- R18 Deleting a rate
-- Expected error: rates are never deleted
BEGIN;
SET LOCAL search_path TO brightpath;
SET LOCAL brightpath.staff_user_id = '2';
DELETE FROM student_rate WHERE student_rate_id = 6;
ROLLBACK;

-- Session places

-- R19 A third student in a full 2-place session
-- Expected error: is full
BEGIN;
SET LOCAL search_path TO brightpath;
SET LOCAL brightpath.staff_user_id = '2';
INSERT INTO tutoring_session (tutoring_session_id, tutor_id, subject_id, scheduled_start, duration_minutes, max_participants)
VALUES (900010, 4, 2, '2030-03-05 10:00+00', 60, 2);
INSERT INTO session_participant (tutoring_session_id, student_id) VALUES (900010, 1), (900010, 2);
INSERT INTO session_participant (tutoring_session_id, student_id) VALUES (900010, 3);
ROLLBACK;

-- R20 The same student booked twice into one session
-- Expected error: session_participant_pkey
BEGIN;
SET LOCAL search_path TO brightpath;
SET LOCAL brightpath.staff_user_id = '2';
INSERT INTO tutoring_session (tutoring_session_id, tutor_id, subject_id, scheduled_start, duration_minutes, max_participants)
VALUES (900010, 4, 2, '2030-03-05 10:00+00', 60, 2);
INSERT INTO session_participant (tutoring_session_id, student_id) VALUES (900010, 1);
INSERT INTO session_participant (tutoring_session_id, student_id) VALUES (900010, 1);
ROLLBACK;

-- R21 Bringing back a withdrawn student after the place was taken
-- Expected error: is full
BEGIN;
SET LOCAL search_path TO brightpath;
SET LOCAL brightpath.staff_user_id = '2';
INSERT INTO tutoring_session (tutoring_session_id, tutor_id, subject_id, scheduled_start, duration_minutes, max_participants)
VALUES (900010, 4, 2, '2030-03-05 10:00+00', 60, 2);
INSERT INTO session_participant (tutoring_session_id, student_id) VALUES (900010, 1), (900010, 2);
UPDATE session_participant SET attendance_status = 'WITHDRAWN', withdrawn_at = now()
WHERE tutoring_session_id = 900010 AND student_id = 2;
INSERT INTO session_participant (tutoring_session_id, student_id) VALUES (900010, 3);
UPDATE session_participant SET attendance_status = 'BOOKED', withdrawn_at = NULL
WHERE tutoring_session_id = 900010 AND student_id = 2;
ROLLBACK;

-- R22 Lowering the places below the students already booked
-- Expected error: capacity cannot be lowered
BEGIN;
SET LOCAL search_path TO brightpath;
SET LOCAL brightpath.staff_user_id = '2';
INSERT INTO tutoring_session (tutoring_session_id, tutor_id, subject_id, scheduled_start, duration_minutes, max_participants)
VALUES (900010, 4, 2, '2030-03-05 10:00+00', 60, 2);
INSERT INTO session_participant (tutoring_session_id, student_id) VALUES (900010, 1), (900010, 2);
UPDATE tutoring_session SET max_participants = 1 WHERE tutoring_session_id = 900010;
ROLLBACK;

-- R23 A second student in a one-to-one session
-- Expected error: is full
BEGIN;
SET LOCAL search_path TO brightpath;
SET LOCAL brightpath.staff_user_id = '2';
INSERT INTO tutoring_session (tutoring_session_id, tutor_id, subject_id, scheduled_start, duration_minutes)
VALUES (900010, 4, 2, '2030-03-05 10:00+00', 60);
INSERT INTO session_participant (tutoring_session_id, student_id) VALUES (900010, 1);
INSERT INTO session_participant (tutoring_session_id, student_id) VALUES (900010, 2);
ROLLBACK;

-- R24 WITHDRAWN without the time of withdrawal
-- Expected error: session_participant_withdrawal_check
BEGIN;
SET LOCAL search_path TO brightpath;
SET LOCAL brightpath.staff_user_id = '2';
INSERT INTO tutoring_session (tutoring_session_id, tutor_id, subject_id, scheduled_start, duration_minutes)
VALUES (900010, 4, 2, '2030-03-05 10:00+00', 60);
INSERT INTO session_participant (tutoring_session_id, student_id) VALUES (900010, 1);
UPDATE session_participant SET attendance_status = 'WITHDRAWN' WHERE tutoring_session_id = 900010;
ROLLBACK;

-- Attendance and billing

-- R25 ATTENDED for a session that has not been held yet
-- Expected error: only be recorded for a HELD session
BEGIN;
SET LOCAL search_path TO brightpath;
SET LOCAL brightpath.staff_user_id = '2';
INSERT INTO tutoring_session (tutoring_session_id, tutor_id, subject_id, scheduled_start, duration_minutes)
VALUES (900010, 4, 2, '2030-03-05 10:00+00', 60);
INSERT INTO session_participant (tutoring_session_id, student_id) VALUES (900010, 1);
UPDATE session_participant SET attendance_status = 'ATTENDED' WHERE tutoring_session_id = 900010;
ROLLBACK;

-- R26 Changing what session 36 (the disputed bill, GHS 60) was billed
-- Expected error: cannot be changed
BEGIN;
SET LOCAL search_path TO brightpath;
SET LOCAL brightpath.staff_user_id = '2';
UPDATE session_participant SET applied_hourly_rate_ghs = 70 WHERE tutoring_session_id = 36;
ROLLBACK;

-- R27 Billing a different rate than the one in force (Selorm's rate is 80)
-- Expected error: must be the rate in force
BEGIN;
SET LOCAL search_path TO brightpath;
SET LOCAL brightpath.staff_user_id = '2';
INSERT INTO tutoring_session (tutoring_session_id, tutor_id, subject_id, scheduled_start, duration_minutes, status)
VALUES (900020, 4, 2, '2025-02-20 10:00 Africa/Accra', 60, 'HELD');
INSERT INTO session_participant (tutoring_session_id, student_id, attendance_status, applied_hourly_rate_ghs)
VALUES (900020, 1, 'ATTENDED', 10);
ROLLBACK;

-- R28 ATTENDED for a student who has no rate
-- Expected error: has no rate in force
BEGIN;
SET LOCAL search_path TO brightpath;
SET LOCAL brightpath.staff_user_id = '2';
INSERT INTO student (student_id, full_name) VALUES (900001, 'Test Student Without Rate');
INSERT INTO tutoring_session (tutoring_session_id, tutor_id, subject_id, scheduled_start, duration_minutes, status)
VALUES (900020, 4, 2, '2025-02-20 10:00 Africa/Accra', 60, 'HELD');
INSERT INTO session_participant (tutoring_session_id, student_id, attendance_status)
VALUES (900020, 900001, 'ATTENDED');
ROLLBACK;

-- R29 A NO_SHOW with a billed rate
-- Expected error: session_participant_billing_check
BEGIN;
SET LOCAL search_path TO brightpath;
SET LOCAL brightpath.staff_user_id = '2';
INSERT INTO tutoring_session (tutoring_session_id, tutor_id, subject_id, scheduled_start, duration_minutes, status)
VALUES (900020, 4, 2, '2025-02-20 10:00 Africa/Accra', 60, 'HELD');
INSERT INTO session_participant (tutoring_session_id, student_id, attendance_status, applied_hourly_rate_ghs)
VALUES (900020, 1, 'NO_SHOW', 80);
ROLLBACK;

-- R30 Setting held session 1 back to SCHEDULED
-- Expected error: must stay HELD
BEGIN;
SET LOCAL search_path TO brightpath;
SET LOCAL brightpath.staff_user_id = '2';
UPDATE tutoring_session SET status = 'SCHEDULED' WHERE tutoring_session_id = 1;
ROLLBACK;

-- R31 A HELD session with no students
-- Expected error: has no participants
BEGIN;
SET LOCAL search_path TO brightpath;
SET LOCAL brightpath.staff_user_id = '2';
SET CONSTRAINTS held_session_has_participant IMMEDIATE;
INSERT INTO tutoring_session (tutor_id, subject_id, scheduled_start, duration_minutes, status)
VALUES (4, 2, '2025-02-20 10:00 Africa/Accra', 60, 'HELD');
ROLLBACK;

-- Progress notes

-- R32 A note for a student who was not in the session (session 1 is Selorm's)
-- Expected error: foreign key constraint
BEGIN;
SET LOCAL search_path TO brightpath;
SET LOCAL brightpath.staff_user_id = '2';
INSERT INTO progress_note (tutoring_session_id, student_id, note_text, recorded_by)
VALUES (1, 2, 'Good work', 2);
ROLLBACK;

-- R33 A note for a no-show (session 23, Abena Osei)
-- Expected error: only for a student who ATTENDED
BEGIN;
SET LOCAL search_path TO brightpath;
SET LOCAL brightpath.staff_user_id = '2';
INSERT INTO progress_note (tutoring_session_id, student_id, note_text, recorded_by)
VALUES (23, 4, 'Did not attend', 2);
ROLLBACK;

-- R34 An empty note
-- Expected error: progress_note_note_text_check
BEGIN;
SET LOCAL search_path TO brightpath;
SET LOCAL brightpath.staff_user_id = '2';
INSERT INTO progress_note (tutoring_session_id, student_id, note_text, recorded_by)
VALUES (1, 1, '   ', 2);
ROLLBACK;

-- R35 Changing a student with notes to NO_SHOW (session 2, Esi Quaye)
-- Expected error: must stay ATTENDED
BEGIN;
SET LOCAL search_path TO brightpath;
SET LOCAL brightpath.staff_user_id = '2';
UPDATE session_participant SET attendance_status = 'NO_SHOW' WHERE tutoring_session_id = 2 AND student_id = 2;
ROLLBACK;

-- Rescheduling

-- R36 A move that does not start from the session's current time
-- Expected error: must start from the session's current time
BEGIN;
SET LOCAL search_path TO brightpath;
SET LOCAL brightpath.staff_user_id = '2';
INSERT INTO tutoring_session (tutoring_session_id, tutor_id, subject_id, scheduled_start, duration_minutes)
VALUES (900030, 4, 2, '2030-04-01 10:00+00', 60);
INSERT INTO session_reschedule (tutoring_session_id, previous_start, previous_duration_minutes,
                                new_start, new_duration_minutes, requested_by_party, rescheduled_by)
VALUES (900030, '2030-04-01 09:00+00', 60, '2030-04-01 11:00+00', 60, 'STUDENT_FAMILY', 2);
ROLLBACK;

-- R37 A move onto another session of the same tutor
-- Expected error: tutoring_session_no_tutor_overlap
BEGIN;
SET LOCAL search_path TO brightpath;
SET LOCAL brightpath.staff_user_id = '2';
INSERT INTO tutoring_session (tutoring_session_id, tutor_id, subject_id, scheduled_start, duration_minutes)
VALUES (900030, 4, 2, '2030-04-01 10:00+00', 60),
       (900031, 4, 2, '2030-04-01 12:00+00', 60);
INSERT INTO session_reschedule (tutoring_session_id, previous_start, previous_duration_minutes,
                                new_start, new_duration_minutes, requested_by_party, rescheduled_by)
VALUES (900030, '2030-04-01 10:00+00', 60, '2030-04-01 12:00+00', 60, 'CENTRE', 2);
ROLLBACK;

-- R38 A move with the wrong sequence number (the first move must be number 1)
-- Expected error: must be number
BEGIN;
SET LOCAL search_path TO brightpath;
SET LOCAL brightpath.staff_user_id = '2';
INSERT INTO tutoring_session (tutoring_session_id, tutor_id, subject_id, scheduled_start, duration_minutes)
VALUES (900030, 4, 2, '2030-04-01 10:00+00', 60);
INSERT INTO session_reschedule (tutoring_session_id, sequence_no, previous_start, previous_duration_minutes,
                                new_start, new_duration_minutes, requested_by_party, rescheduled_by)
VALUES (900030, 5, '2030-04-01 10:00+00', 60, '2030-04-01 11:00+00', 60, 'CENTRE', 2);
ROLLBACK;

-- R39 A "move" to the same time
-- Expected error: session_reschedule_must_change_check
BEGIN;
SET LOCAL search_path TO brightpath;
SET LOCAL brightpath.staff_user_id = '2';
INSERT INTO tutoring_session (tutoring_session_id, tutor_id, subject_id, scheduled_start, duration_minutes)
VALUES (900030, 4, 2, '2030-04-01 10:00+00', 60);
INSERT INTO session_reschedule (tutoring_session_id, previous_start, previous_duration_minutes,
                                new_start, new_duration_minutes, requested_by_party, rescheduled_by)
VALUES (900030, '2030-04-01 10:00+00', 60, '2030-04-01 10:00+00', 60, 'CENTRE', 2);
ROLLBACK;

-- R40 Changing a session's time directly instead of through a reschedule
-- Expected error: session_reschedule row
BEGIN;
SET LOCAL search_path TO brightpath;
SET LOCAL brightpath.staff_user_id = '2';
INSERT INTO tutoring_session (tutoring_session_id, tutor_id, subject_id, scheduled_start, duration_minutes)
VALUES (900030, 4, 2, '2030-04-01 10:00+00', 60);
UPDATE tutoring_session SET scheduled_start = '2030-04-01 13:00+00' WHERE tutoring_session_id = 900030;
ROLLBACK;

-- R41 Rescheduling a session that was already held (session 36)
-- Expected error: cannot be rescheduled
BEGIN;
SET LOCAL search_path TO brightpath;
SET LOCAL brightpath.staff_user_id = '2';
INSERT INTO session_reschedule (tutoring_session_id, previous_start, previous_duration_minutes,
                                new_start, new_duration_minutes, requested_by_party, rescheduled_by)
VALUES (36, '2025-02-19 18:00 Africa/Accra', 60, '2025-02-20 18:00 Africa/Accra', 60, 'CENTRE', 2);
ROLLBACK;

-- R42 Editing session 36's reschedule history
-- Expected error: reschedule history cannot be changed
BEGIN;
SET LOCAL search_path TO brightpath;
SET LOCAL brightpath.staff_user_id = '2';
UPDATE session_reschedule SET reason = 'edited' WHERE tutoring_session_id = 36;
ROLLBACK;

-- R43 Deleting session 36's reschedule history
-- Expected error: reschedule history cannot be changed
BEGIN;
SET LOCAL search_path TO brightpath;
SET LOCAL brightpath.staff_user_id = '2';
DELETE FROM session_reschedule WHERE tutoring_session_id = 36;
ROLLBACK;

-- Deleting history

-- R44 Deleting a session
-- Expected error: sessions are cancelled, never deleted
BEGIN;
SET LOCAL search_path TO brightpath;
SET LOCAL brightpath.staff_user_id = '2';
DELETE FROM tutoring_session WHERE tutoring_session_id = 1;
ROLLBACK;

-- R45 Deleting a student who has sessions
-- Expected error: foreign key constraint
BEGIN;
SET LOCAL search_path TO brightpath;
SET LOCAL brightpath.staff_user_id = '2';
DELETE FROM student WHERE student_id = 1;
ROLLBACK;

-- R46 Removing an attended student from a session
-- Expected error: set it to WITHDRAWN instead
BEGIN;
SET LOCAL search_path TO brightpath;
SET LOCAL brightpath.staff_user_id = '2';
DELETE FROM session_participant WHERE tutoring_session_id = 1;
ROLLBACK;

-- R47 Deleting a staff user who appears in the history
-- Expected error: foreign key constraint
BEGIN;
SET LOCAL search_path TO brightpath;
SET LOCAL brightpath.staff_user_id = '2';
DELETE FROM staff_user WHERE staff_user_id = 1;
ROLLBACK;

-- Guardians, subjects and staff

-- R48 Fiifi Tetteh's guardian email again, in capitals (as in CSV row 41)
-- Expected error: guardian_email_unique
BEGIN;
SET LOCAL search_path TO brightpath;
SET LOCAL brightpath.staff_user_id = '2';
INSERT INTO guardian (full_name, email) VALUES ('Mr Tetteh', 'TETTEH.G@EXAMPLE.COM');
ROLLBACK;

-- R49 A second primary contact for Fiifi Tetteh
-- Expected error: student_guardian_one_primary
BEGIN;
SET LOCAL search_path TO brightpath;
SET LOCAL brightpath.staff_user_id = '2';
INSERT INTO guardian (guardian_id, full_name, phone) VALUES (900001, 'Test Guardian', '0200000000');
INSERT INTO student_guardian (student_id, guardian_id, is_primary_contact) VALUES (7, 900001, true);
ROLLBACK;

-- R50 A subject name that differs only in capitals
-- Expected error: subject_name_unique
BEGIN;
SET LOCAL search_path TO brightpath;
SET LOCAL brightpath.staff_user_id = '2';
INSERT INTO subject (subject_name) VALUES ('MATHS');
ROLLBACK;

-- R51 An unknown staff role
-- Expected error: staff_user_role_check
BEGIN;
SET LOCAL search_path TO brightpath;
SET LOCAL brightpath.staff_user_id = '2';
INSERT INTO staff_user (username, full_name, role) VALUES ('test.owner', 'Test Owner', 'OWNER');
ROLLBACK;

-- Audit log

-- R52 Editing the audit log
-- Expected error: the audit log cannot be changed
BEGIN;
SET LOCAL search_path TO brightpath;
SET LOCAL brightpath.staff_user_id = '2';
UPDATE audit_log SET changed_by = 2;
ROLLBACK;

-- R53 Deleting from the audit log
-- Expected error: the audit log cannot be changed
BEGIN;
SET LOCAL search_path TO brightpath;
SET LOCAL brightpath.staff_user_id = '2';
DELETE FROM audit_log;
ROLLBACK;

-- R54 Emptying the audit log with TRUNCATE
-- Expected error: the audit log cannot be changed
BEGIN;
SET LOCAL search_path TO brightpath;
SET LOCAL brightpath.staff_user_id = '2';
TRUNCATE audit_log;
ROLLBACK;

-- R55 A change without a staff user (no brightpath.staff_user_id set)
-- Expected error: no staff user given
BEGIN;
SET LOCAL search_path TO brightpath;
INSERT INTO student (full_name) VALUES ('Anonymous');
ROLLBACK;

-- Names

-- R56 A student with an empty name
-- Expected error: student_full_name_not_blank
BEGIN;
SET LOCAL search_path TO brightpath;
SET LOCAL brightpath.staff_user_id = '2';
INSERT INTO student (full_name) VALUES ('');
ROLLBACK;

-- R57 A student whose name is only spaces and a tab
-- Expected error: student_full_name_not_blank
BEGIN;
SET LOCAL search_path TO brightpath;
SET LOCAL brightpath.staff_user_id = '2';
INSERT INTO student (full_name) VALUES (E'   \t');
ROLLBACK;

-- R58 Renaming a tutor to spaces
-- Expected error: tutor_full_name_not_blank
BEGIN;
SET LOCAL search_path TO brightpath;
SET LOCAL brightpath.staff_user_id = '2';
UPDATE tutor SET full_name = '   ' WHERE full_name = 'Ms Owusu';
ROLLBACK;

-- Legacy import

-- R59 A manager switching on the legacy-import exception to book an UNVERIFIED qualification
-- Expected error: is not confirmed for subject
BEGIN;
SET LOCAL search_path TO brightpath;
SET LOCAL brightpath.staff_user_id = '2';
SET LOCAL brightpath.legacy_import = 'on';
INSERT INTO tutoring_session (tutor_id, subject_id, scheduled_start, duration_minutes)
VALUES (1, 1, '2030-05-02 09:00+00', 60);
ROLLBACK;

-- Student double-booking

-- R60 A student booked with a second tutor at an overlapping time
-- Expected error: is already booked into session
BEGIN;
SET LOCAL search_path TO brightpath;
SET LOCAL brightpath.staff_user_id = '2';
INSERT INTO tutoring_session (tutoring_session_id, tutor_id, subject_id, scheduled_start, duration_minutes)
VALUES (900040, 4, 2, '2030-06-03 10:00+00', 60),
       (900041, 3, 2, '2030-06-03 10:30+00', 60);
INSERT INTO session_participant (tutoring_session_id, student_id) VALUES (900040, 1);
INSERT INTO session_participant (tutoring_session_id, student_id) VALUES (900041, 1);
ROLLBACK;

-- R61 Rescheduling a session onto a time when its student is busy with another tutor
-- Expected error: is already booked into session
BEGIN;
SET LOCAL search_path TO brightpath;
SET LOCAL brightpath.staff_user_id = '2';
INSERT INTO tutoring_session (tutoring_session_id, tutor_id, subject_id, scheduled_start, duration_minutes)
VALUES (900040, 4, 2, '2030-06-03 10:00+00', 60),
       (900041, 3, 2, '2030-06-03 12:00+00', 60);
INSERT INTO session_participant (tutoring_session_id, student_id) VALUES (900040, 1), (900041, 1);
INSERT INTO session_reschedule (tutoring_session_id, previous_start, previous_duration_minutes,
                                new_start, new_duration_minutes, requested_by_party, rescheduled_by)
VALUES (900041, '2030-06-03 12:00+00', 60, '2030-06-03 10:30+00', 60, 'CENTRE', 2);
ROLLBACK;

-- R62 Bringing back a cancelled session whose student has since been booked at that time
-- Expected error: is already booked into session
BEGIN;
SET LOCAL search_path TO brightpath;
SET LOCAL brightpath.staff_user_id = '2';
INSERT INTO tutoring_session (tutoring_session_id, tutor_id, subject_id, scheduled_start, duration_minutes)
VALUES (900041, 3, 2, '2030-06-03 10:00+00', 60);
INSERT INTO session_participant (tutoring_session_id, student_id) VALUES (900041, 1);
UPDATE tutoring_session SET status = 'CANCELLED', cancelled_by = 2, cancelled_at = now(), cancellation_party = 'CENTRE'
WHERE tutoring_session_id = 900041;
INSERT INTO tutoring_session (tutoring_session_id, tutor_id, subject_id, scheduled_start, duration_minutes)
VALUES (900040, 4, 2, '2030-06-03 10:00+00', 60);
INSERT INTO session_participant (tutoring_session_id, student_id) VALUES (900040, 1);
UPDATE tutoring_session SET status = 'SCHEDULED', cancelled_by = NULL, cancelled_at = NULL, cancellation_party = NULL
WHERE tutoring_session_id = 900041;
ROLLBACK;

-- Reference names

-- R63 A guardian name made only of spaces
-- Expected error: guardian_full_name_not_blank
BEGIN;
SET LOCAL search_path TO brightpath;
SET LOCAL brightpath.staff_user_id = '2';
INSERT INTO guardian (full_name, phone) VALUES ('   ', '0200000000');
ROLLBACK;

-- R64 A subject renamed to an empty name
-- Expected error: subject_name_not_blank
BEGIN;
SET LOCAL search_path TO brightpath;
SET LOCAL brightpath.staff_user_id = '2';
UPDATE subject SET subject_name = '' WHERE subject_id = 1;
ROLLBACK;

-- R65 A staff user whose username is a tab
-- Expected error: staff_user_username_not_blank
BEGIN;
SET LOCAL search_path TO brightpath;
SET LOCAL brightpath.staff_user_id = '2';
INSERT INTO staff_user (username, full_name, role) VALUES (E'\t', 'New Administrator', 'ADMINISTRATOR');
ROLLBACK;

-- R66 A staff user with a blank full name
-- Expected error: staff_user_full_name_not_blank
BEGIN;
SET LOCAL search_path TO brightpath;
SET LOCAL brightpath.staff_user_id = '2';
INSERT INTO staff_user (username, full_name, role) VALUES ('new.admin', ' ', 'ADMINISTRATOR');
ROLLBACK;

-- Inactive students and tutors

-- R67 Booking an inactive student
-- Expected error: is inactive and cannot be booked
BEGIN;
SET LOCAL search_path TO brightpath;
SET LOCAL brightpath.staff_user_id = '2';
UPDATE student SET is_active = false WHERE student_id = 1;
INSERT INTO tutoring_session (tutoring_session_id, tutor_id, subject_id, scheduled_start, duration_minutes)
VALUES (900050, 4, 2, '2031-01-06 09:00+00', 60);
INSERT INTO session_participant (tutoring_session_id, student_id) VALUES (900050, 1);
ROLLBACK;

-- R68 Swapping a booking over to an inactive student
-- Expected error: is inactive and cannot be booked
BEGIN;
SET LOCAL search_path TO brightpath;
SET LOCAL brightpath.staff_user_id = '2';
INSERT INTO tutoring_session (tutoring_session_id, tutor_id, subject_id, scheduled_start, duration_minutes)
VALUES (900050, 4, 2, '2031-01-06 09:00+00', 60);
INSERT INTO session_participant (tutoring_session_id, student_id) VALUES (900050, 1);
UPDATE student SET is_active = false WHERE student_id = 2;
UPDATE session_participant SET student_id = 2 WHERE tutoring_session_id = 900050;
ROLLBACK;

-- R69 A new session for an inactive tutor
-- Expected error: is inactive and cannot be given sessions
BEGIN;
SET LOCAL search_path TO brightpath;
SET LOCAL brightpath.staff_user_id = '2';
UPDATE tutor SET is_active = false WHERE tutor_id = 4;
INSERT INTO tutoring_session (tutoring_session_id, tutor_id, subject_id, scheduled_start, duration_minutes)
VALUES (900050, 4, 2, '2031-01-06 09:00+00', 60);
ROLLBACK;

-- R70 Handing a scheduled session to an inactive tutor
-- Expected error: is inactive and cannot be given sessions
BEGIN;
SET LOCAL search_path TO brightpath;
SET LOCAL brightpath.staff_user_id = '2';
INSERT INTO tutoring_session (tutoring_session_id, tutor_id, subject_id, scheduled_start, duration_minutes)
VALUES (900050, 4, 2, '2031-01-06 09:00+00', 60);
UPDATE tutor SET is_active = false WHERE tutor_id = 3;
UPDATE tutoring_session SET tutor_id = 3 WHERE tutoring_session_id = 900050;
ROLLBACK;
