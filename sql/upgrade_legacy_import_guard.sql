-- Bright Path Tutoring Centre - limit the legacy-import exception to the SYSTEM import user
-- Run from the project folder: psql -h localhost -U postgres -d brightpath_tutoring -f sql/upgrade_legacy_import_guard.sql
-- Before: any client could set brightpath.legacy_import = 'on' and book a session on an UNVERIFIED
-- tutor-subject pair. After: the exception applies only when the staff user making the change has
-- role SYSTEM (the seed's legacy.import user). Changes no rows. Safe to run more than once.

BEGIN;

CREATE OR REPLACE FUNCTION brightpath.tutoring_session_rules() RETURNS trigger
LANGUAGE plpgsql SET search_path = brightpath, public AS $$
DECLARE
    pair_changed boolean := TG_OP = 'INSERT';
    booked       integer;
BEGIN
    IF TG_OP = 'UPDATE' THEN
        pair_changed := (NEW.tutor_id, NEW.subject_id) IS DISTINCT FROM (OLD.tutor_id, OLD.subject_id);
    END IF;

    IF pair_changed
       AND EXISTS (SELECT 1 FROM tutor_subject
                   WHERE tutor_id = NEW.tutor_id AND subject_id = NEW.subject_id
                     AND qualification_status = 'UNVERIFIED')
       AND NOT (coalesce(current_setting('brightpath.legacy_import', true), '') = 'on'
                AND EXISTS (SELECT 1 FROM staff_user
                            WHERE staff_user_id::text = current_setting('brightpath.staff_user_id', true)
                              AND role = 'SYSTEM')) THEN
        RAISE EXCEPTION 'tutor % is not confirmed for subject %', NEW.tutor_id, NEW.subject_id;
    END IF;

    IF TG_OP = 'UPDATE' THEN
        IF (NEW.scheduled_start, NEW.duration_minutes) IS DISTINCT FROM (OLD.scheduled_start, OLD.duration_minutes)
           AND NOT EXISTS (
               SELECT 1 FROM session_reschedule r
               WHERE r.tutoring_session_id = NEW.tutoring_session_id
                 AND r.new_start = NEW.scheduled_start
                 AND r.new_duration_minutes = NEW.duration_minutes
                 AND r.sequence_no = (SELECT max(sequence_no) FROM session_reschedule
                                      WHERE tutoring_session_id = NEW.tutoring_session_id)) THEN
            RAISE EXCEPTION 'session times can only be changed by adding a session_reschedule row';
        END IF;

        IF OLD.status = 'HELD' AND NEW.status <> 'HELD'
           AND EXISTS (SELECT 1 FROM session_participant
                       WHERE tutoring_session_id = OLD.tutoring_session_id
                         AND attendance_status IN ('ATTENDED', 'NO_SHOW')) THEN
            RAISE EXCEPTION 'session % has recorded attendance and must stay HELD', OLD.tutoring_session_id;
        END IF;

        IF NEW.max_participants < OLD.max_participants THEN
            SELECT count(*) INTO booked FROM session_participant
            WHERE tutoring_session_id = NEW.tutoring_session_id AND attendance_status <> 'WITHDRAWN';
            IF booked > NEW.max_participants THEN
                RAISE EXCEPTION 'session % has % students booked; capacity cannot be lowered to %',
                    NEW.tutoring_session_id, booked, NEW.max_participants;
            END IF;
        END IF;
    END IF;

    RETURN NEW;
END $$;

COMMIT;
