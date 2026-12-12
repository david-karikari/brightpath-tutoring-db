-- Bright Path Tutoring Centre - refuse new bookings for inactive students and tutors
-- Run from the project folder: psql -h localhost -U postgres -d brightpath_tutoring -f sql/upgrade_active_bookings.sql
-- Changes no rows. The rule applies to new bookings only: sessions already booked for a student or
-- tutor who is now inactive are kept, and the first query lists the scheduled ones so they can be
-- cancelled or moved by hand. Safe to run more than once.

-- Scheduled sessions of inactive students or tutors
-- Expected: no rows
SELECT ts.tutoring_session_id, ts.scheduled_start, t.full_name AS tutor, st.full_name AS student
FROM brightpath.tutoring_session AS ts
JOIN brightpath.tutor AS t ON t.tutor_id = ts.tutor_id
LEFT JOIN brightpath.session_participant AS sp ON sp.tutoring_session_id = ts.tutoring_session_id
                                              AND sp.attendance_status <> 'WITHDRAWN'
LEFT JOIN brightpath.student AS st ON st.student_id = sp.student_id
WHERE ts.status = 'SCHEDULED' AND (NOT t.is_active OR NOT st.is_active)
ORDER BY ts.scheduled_start;

BEGIN;

CREATE OR REPLACE FUNCTION brightpath.session_participant_active_student() RETURNS trigger
LANGUAGE plpgsql SET search_path = brightpath, public AS $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM student WHERE student_id = NEW.student_id AND is_active) THEN
        RAISE EXCEPTION 'student % is inactive and cannot be booked', NEW.student_id;
    END IF;
    RETURN NEW;
END $$;

CREATE OR REPLACE TRIGGER session_participant_active_student
    BEFORE INSERT OR UPDATE OF student_id ON brightpath.session_participant
    FOR EACH ROW EXECUTE FUNCTION brightpath.session_participant_active_student();

CREATE OR REPLACE FUNCTION brightpath.tutoring_session_active_tutor() RETURNS trigger
LANGUAGE plpgsql SET search_path = brightpath, public AS $$
BEGIN
    IF (TG_OP = 'INSERT' OR NEW.tutor_id <> OLD.tutor_id)
       AND NOT EXISTS (SELECT 1 FROM tutor WHERE tutor_id = NEW.tutor_id AND is_active) THEN
        RAISE EXCEPTION 'tutor % is inactive and cannot be given sessions', NEW.tutor_id;
    END IF;
    RETURN NEW;
END $$;

CREATE OR REPLACE TRIGGER tutoring_session_active_tutor
    BEFORE INSERT OR UPDATE OF tutor_id ON brightpath.tutoring_session
    FOR EACH ROW EXECUTE FUNCTION brightpath.tutoring_session_active_tutor();

COMMIT;
