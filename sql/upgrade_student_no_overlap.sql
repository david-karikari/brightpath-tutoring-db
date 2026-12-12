-- Bright Path Tutoring Centre - refuse overlapping bookings for one student (AMB-21)
-- Run from the project folder: psql -h localhost -U postgres -d brightpath_tutoring -f sql/upgrade_student_no_overlap.sql
-- Changes no rows. The new rule applies to future changes only, so the first query lists any
-- existing overlaps (expected: none); correct those by hand. Safe to run more than once.

-- Students already booked into two overlapping active sessions
-- Expected: no rows
SELECT a.student_id, a.tutoring_session_id AS session_a, b.tutoring_session_id AS session_b
FROM brightpath.session_participant AS a
JOIN brightpath.tutoring_session AS sa ON sa.tutoring_session_id = a.tutoring_session_id
JOIN brightpath.session_participant AS b ON b.student_id = a.student_id
                                         AND b.tutoring_session_id > a.tutoring_session_id
JOIN brightpath.tutoring_session AS sb ON sb.tutoring_session_id = b.tutoring_session_id
WHERE sa.status IN ('SCHEDULED', 'HELD') AND sb.status IN ('SCHEDULED', 'HELD')
  AND a.attendance_status <> 'WITHDRAWN' AND b.attendance_status <> 'WITHDRAWN'
  AND brightpath.session_slot(sa.scheduled_start, sa.duration_minutes)
      && brightpath.session_slot(sb.scheduled_start, sb.duration_minutes);

BEGIN;

CREATE OR REPLACE FUNCTION brightpath.student_no_overlap(p_student_id bigint, p_session_id bigint) RETURNS void
LANGUAGE plpgsql SET search_path = brightpath, public AS $$
DECLARE
    clash bigint;
BEGIN
    PERFORM 1 FROM student WHERE student_id = p_student_id FOR NO KEY UPDATE;

    SELECT other.tutoring_session_id INTO clash
    FROM tutoring_session AS this
    JOIN session_participant AS sp ON sp.student_id = p_student_id
                                  AND sp.tutoring_session_id <> this.tutoring_session_id
                                  AND sp.attendance_status <> 'WITHDRAWN'
    JOIN tutoring_session AS other ON other.tutoring_session_id = sp.tutoring_session_id
                                  AND other.status IN ('SCHEDULED', 'HELD')
    WHERE this.tutoring_session_id = p_session_id
      AND this.status IN ('SCHEDULED', 'HELD')
      AND session_slot(this.scheduled_start, this.duration_minutes)
          && session_slot(other.scheduled_start, other.duration_minutes)
    LIMIT 1;

    IF clash IS NOT NULL THEN
        RAISE EXCEPTION 'student % is already booked into session % at that time', p_student_id, clash;
    END IF;
END $$;

CREATE OR REPLACE FUNCTION brightpath.session_participant_no_overlap() RETURNS trigger
LANGUAGE plpgsql SET search_path = brightpath, public AS $$
BEGIN
    IF NEW.attendance_status <> 'WITHDRAWN' THEN
        PERFORM student_no_overlap(NEW.student_id, NEW.tutoring_session_id);
    END IF;
    RETURN NULL;
END $$;

CREATE OR REPLACE TRIGGER session_participant_no_overlap
    AFTER INSERT OR UPDATE OF student_id, tutoring_session_id, attendance_status ON brightpath.session_participant
    FOR EACH ROW EXECUTE FUNCTION brightpath.session_participant_no_overlap();

CREATE OR REPLACE FUNCTION brightpath.tutoring_session_no_student_overlap() RETURNS trigger
LANGUAGE plpgsql SET search_path = brightpath, public AS $$
DECLARE
    booked bigint;
BEGIN
    IF NEW.status IN ('SCHEDULED', 'HELD') THEN
        FOR booked IN SELECT student_id FROM session_participant
                      WHERE tutoring_session_id = NEW.tutoring_session_id
                        AND attendance_status <> 'WITHDRAWN'
                      ORDER BY student_id LOOP
            PERFORM student_no_overlap(booked, NEW.tutoring_session_id);
        END LOOP;
    END IF;
    RETURN NULL;
END $$;

CREATE OR REPLACE TRIGGER tutoring_session_no_student_overlap
    AFTER UPDATE OF scheduled_start, duration_minutes, status ON brightpath.tutoring_session
    FOR EACH ROW EXECUTE FUNCTION brightpath.tutoring_session_no_student_overlap();

COMMIT;
