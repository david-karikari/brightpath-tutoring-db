-- Bright Path Tutoring Centre - legacy data migration

BEGIN;
SET LOCAL search_path TO brightpath, public;

-- 0. Source data
CREATE TEMP TABLE src_session ON COMMIT DROP AS
SELECT session_id::integer                 AS session_id,
       student_name::text                  AS student_name,
       guardian_name::text                 AS guardian_name,
       guardian_phone::text                AS guardian_phone,
       guardian_email::text                AS guardian_email,
       tutor::text                         AS tutor,
       subject::text                       AS subject,
       scheduled_for::timestamp AT TIME ZONE 'Africa/Accra'    AS scheduled_start,
       rescheduled_from::timestamp AT TIME ZONE 'Africa/Accra' AS rescheduled_from,
       duration_min::integer               AS duration_minutes,
       status::text                        AS status,
       hourly_rate_ghs::numeric(8,2)       AS export_rate_ghs,
       progress_notes::text                AS progress_notes
FROM raw_brightpath.sessions;

CREATE TEMP TABLE src_rate_change ON COMMIT DROP AS
SELECT student_name::text           AS student_name,
       old_rate_ghs::numeric(8,2)   AS old_rate_ghs,
       new_rate_ghs::numeric(8,2)   AS new_rate_ghs,
       effective_from::date         AS effective_from,
       changed_by::text             AS changed_by
FROM raw_brightpath.rate_changes;

CREATE TEMP TABLE src_tutor_subject ON COMMIT DROP AS
SELECT DISTINCT t.tutor::text AS tutor, btrim(s.subject) AS subject
FROM raw_brightpath.tutors t
CROSS JOIN LATERAL unnest(string_to_array(t.subjects::text, ';')) AS s(subject);

CREATE TEMP TABLE seed_excluded (session_id integer PRIMARY KEY, reason text NOT NULL) ON COMMIT DROP;
INSERT INTO seed_excluded VALUES
    (40, 'Double booking: same tutor (Mr Adjei) and slot (2025-02-25 13:00) as session 39. '
         'Session 39 is kept (AMB-02); which booking really happened needs the manager''s confirmation.');

CREATE TEMP TABLE seed_chain ON COMMIT DROP AS
WITH RECURSIVE chain AS (
    SELECT s.session_id AS head_id, s.session_id, 1 AS step
    FROM src_session s
    WHERE s.rescheduled_from IS NULL
    UNION ALL
    SELECT c.head_id, n.session_id, c.step + 1
    FROM chain c
    JOIN src_session p ON p.session_id = c.session_id
    JOIN src_session n ON n.student_name = p.student_name AND n.tutor = p.tutor
                      AND n.subject = p.subject AND n.rescheduled_from = p.scheduled_start
)
SELECT head_id, session_id, step,
       step = max(step) OVER (PARTITION BY head_id) AS is_last
FROM chain;

CREATE TEMP TABLE seed_session ON COMMIT DROP AS
SELECT h.session_id                         AS tutoring_session_id,
       h.student_name, h.tutor, h.subject,
       h.scheduled_start                    AS first_start,
       h.duration_minutes                   AS first_duration,
       f.session_id                         AS final_row_id,
       f.status                             AS final_status,
       f.progress_notes,
       h.session_id <> f.session_id         AS was_rescheduled
FROM seed_chain hc
JOIN src_session h ON h.session_id = hc.session_id
JOIN seed_chain fc ON fc.head_id = hc.head_id AND fc.is_last
JOIN src_session f ON f.session_id = fc.session_id
WHERE hc.step = 1
  AND h.session_id NOT IN (SELECT session_id FROM seed_excluded);

CREATE TEMP TABLE seed_move ON COMMIT DROP AS
SELECT c.head_id AS tutoring_session_id, c.step - 1 AS sequence_no,
       p.scheduled_start AS previous_start, p.duration_minutes AS previous_duration,
       n.scheduled_start AS new_start,      n.duration_minutes AS new_duration
FROM seed_chain c
JOIN src_session n ON n.session_id = c.session_id
JOIN seed_chain pc ON pc.head_id = c.head_id AND pc.step = c.step - 1
JOIN src_session p ON p.session_id = pc.session_id
WHERE c.step > 1
  AND c.head_id NOT IN (SELECT session_id FROM seed_excluded);

-- 1. Staff users
-- The import user records its own creation: the first staff user has no one else to act as.
SET LOCAL brightpath.staff_user_id = '1';
INSERT INTO staff_user (staff_user_id, username, full_name, role) VALUES
    (1, 'legacy.import',  'Legacy data import', 'SYSTEM'),
    (2, 'centre.manager', 'Centre manager',     'MANAGER');

SET LOCAL brightpath.legacy_import = 'on';

-- 2. Tutors and subjects
INSERT INTO tutor (tutor_id, full_name)
SELECT row_number() OVER (ORDER BY tutor), tutor
FROM (SELECT tutor FROM src_tutor_subject
      UNION
      SELECT tutor FROM src_session) t;

INSERT INTO subject (subject_id, subject_name)
SELECT row_number() OVER (ORDER BY subject), subject
FROM (SELECT subject FROM src_tutor_subject
      UNION
      SELECT subject FROM src_session) s;

-- 3. Tutor qualifications
INSERT INTO tutor_subject (tutor_id, subject_id, qualification_status, confirmed_by, confirmed_at)
SELECT t.tutor_id, s.subject_id, 'CONFIRMED', 1, now()
FROM src_tutor_subject ts
JOIN tutor t   ON t.full_name = ts.tutor
JOIN subject s ON s.subject_name = ts.subject;

INSERT INTO tutor_subject (tutor_id, subject_id, qualification_status)
SELECT DISTINCT t.tutor_id, s.subject_id, 'UNVERIFIED'
FROM seed_session ss
JOIN tutor t   ON t.full_name = ss.tutor
JOIN subject s ON s.subject_name = ss.subject
WHERE NOT EXISTS (SELECT 1 FROM src_tutor_subject ts WHERE ts.tutor = ss.tutor AND ts.subject = ss.subject);

-- 4. Students and guardians
INSERT INTO student (student_id, full_name)
SELECT row_number() OVER (ORDER BY min(session_id)), student_name
FROM src_session
GROUP BY student_name;

INSERT INTO guardian (guardian_id, full_name, phone, email)
SELECT row_number() OVER (ORDER BY min(st.student_id)), g.guardian_name, g.guardian_phone, lower(g.guardian_email)
FROM src_session g
JOIN student st ON st.full_name = g.student_name
GROUP BY g.guardian_name, g.guardian_phone, lower(g.guardian_email);

INSERT INTO student_guardian (student_id, guardian_id, is_primary_contact)
SELECT DISTINCT st.student_id, g.guardian_id, true
FROM src_session s
JOIN student st  ON st.full_name = s.student_name
JOIN guardian g  ON g.full_name = s.guardian_name AND g.phone = s.guardian_phone
                AND g.email = lower(s.guardian_email);

-- 5. Rate history
INSERT INTO student_rate (student_rate_id, student_id, effective_from, hourly_rate_ghs, authorized_by, change_reason)
SELECT row_number() OVER (ORDER BY student_id, effective_from),
       student_id, effective_from, hourly_rate_ghs, authorized_by, change_reason
FROM (
    SELECT st.student_id,
           DATE '2025-02-01' AS effective_from,
           coalesce(rc.old_rate_ghs, (SELECT DISTINCT s.export_rate_ghs FROM src_session s
                                      WHERE s.student_name = st.full_name)) AS hourly_rate_ghs,
           1 AS authorized_by,
           'Opening rate at legacy import; effective date 2025-02-01 assumed (AMB-03)' AS change_reason
    FROM student st
    LEFT JOIN src_rate_change rc ON rc.student_name = st.full_name
    UNION ALL
    SELECT st.student_id, rc.effective_from, rc.new_rate_ghs, 2, NULL
    FROM src_rate_change rc
    JOIN student st ON st.full_name = rc.student_name
) r;

-- 6. Sessions
INSERT INTO tutoring_session (tutoring_session_id, tutor_id, subject_id, scheduled_start, duration_minutes,
                              max_participants, status, cancelled_by, cancelled_at, cancellation_party)
SELECT ss.tutoring_session_id, t.tutor_id, s.subject_id, ss.first_start, ss.first_duration, 1,
       CASE WHEN ss.was_rescheduled            THEN 'SCHEDULED'
            WHEN ss.final_status = 'CANCELLED' THEN 'CANCELLED'
            ELSE 'HELD' END,
       CASE WHEN NOT ss.was_rescheduled AND ss.final_status = 'CANCELLED' THEN 1 END,
       CASE WHEN NOT ss.was_rescheduled AND ss.final_status = 'CANCELLED' THEN now() END,
       CASE WHEN NOT ss.was_rescheduled AND ss.final_status = 'CANCELLED' THEN 'UNKNOWN' END
FROM seed_session ss
JOIN tutor t   ON t.full_name = ss.tutor
JOIN subject s ON s.subject_name = ss.subject;

-- 7. Reschedules
-- One statement per step: each move must start where the previous one left the session.
INSERT INTO session_reschedule (tutoring_session_id, sequence_no, previous_start, previous_duration_minutes,
                                new_start, new_duration_minutes, requested_by_party, rescheduled_by)
SELECT tutoring_session_id, sequence_no, previous_start, previous_duration, new_start, new_duration, 'UNKNOWN', 1
FROM seed_move
WHERE sequence_no = 1;

INSERT INTO session_reschedule (tutoring_session_id, sequence_no, previous_start, previous_duration_minutes,
                                new_start, new_duration_minutes, requested_by_party, rescheduled_by)
SELECT tutoring_session_id, sequence_no, previous_start, previous_duration, new_start, new_duration, 'UNKNOWN', 1
FROM seed_move
WHERE sequence_no = 2;

-- Stop the seed if the export has a longer chain than the steps above load.
CREATE TEMP TABLE seed_reschedule_guard (
    moves_not_loaded integer CONSTRAINT every_reschedule_loaded CHECK (moves_not_loaded = 0)
) ON COMMIT DROP;
INSERT INTO seed_reschedule_guard
SELECT count(*)
FROM seed_move AS m
WHERE NOT EXISTS (SELECT 1 FROM session_reschedule AS r
                  WHERE r.tutoring_session_id = m.tutoring_session_id AND r.sequence_no = m.sequence_no);

UPDATE tutoring_session ts
SET status             = CASE WHEN ss.final_status = 'CANCELLED' THEN 'CANCELLED' ELSE 'HELD' END,
    cancelled_by       = CASE WHEN ss.final_status = 'CANCELLED' THEN 1 END,
    cancelled_at       = CASE WHEN ss.final_status = 'CANCELLED' THEN now() END,
    cancellation_party = CASE WHEN ss.final_status = 'CANCELLED' THEN 'UNKNOWN' END
FROM seed_session ss
WHERE ss.tutoring_session_id = ts.tutoring_session_id
  AND ss.was_rescheduled;

-- 8. Participants
INSERT INTO session_participant (tutoring_session_id, student_id, attendance_status)
SELECT ss.tutoring_session_id, st.student_id,
       CASE ss.final_status WHEN 'COMPLETED' THEN 'ATTENDED'
                            WHEN 'NO_SHOW'   THEN 'NO_SHOW'
                            ELSE 'BOOKED' END
FROM seed_session ss
JOIN student st ON st.full_name = ss.student_name;

-- 9. Progress notes
INSERT INTO progress_note (tutoring_session_id, student_id, note_text, recorded_by)
SELECT ss.tutoring_session_id, st.student_id, ss.progress_notes, 1
FROM seed_session ss
JOIN student st ON st.full_name = ss.student_name
WHERE ss.progress_notes IS NOT NULL
ORDER BY ss.tutoring_session_id;

-- 10. Excluded source rows, kept for the manager's decision
INSERT INTO legacy_exclusion (source_file, source_key, source_row, reason, excluded_by)
SELECT 'sessions.csv', r.session_id::text, to_jsonb(r), e.reason, 1
FROM raw_brightpath.sessions AS r
JOIN seed_excluded AS e ON e.session_id = r.session_id::integer
ORDER BY r.session_id;

-- 11. Id sequences
SELECT setval(pg_get_serial_sequence('brightpath.staff_user',       'staff_user_id'),       (SELECT max(staff_user_id)       FROM staff_user)),
       setval(pg_get_serial_sequence('brightpath.tutor',            'tutor_id'),            (SELECT max(tutor_id)            FROM tutor)),
       setval(pg_get_serial_sequence('brightpath.subject',          'subject_id'),          (SELECT max(subject_id)          FROM subject)),
       setval(pg_get_serial_sequence('brightpath.student',          'student_id'),          (SELECT max(student_id)          FROM student)),
       setval(pg_get_serial_sequence('brightpath.guardian',         'guardian_id'),         (SELECT max(guardian_id)         FROM guardian)),
       setval(pg_get_serial_sequence('brightpath.student_rate',     'student_rate_id'),     (SELECT max(student_rate_id)     FROM student_rate)),
       setval(pg_get_serial_sequence('brightpath.tutoring_session', 'tutoring_session_id'), (SELECT max(tutoring_session_id) FROM tutoring_session));

COMMIT;

-- Planner statistics for the new rows
ANALYZE brightpath.staff_user, brightpath.tutor, brightpath.subject, brightpath.tutor_subject,
        brightpath.student, brightpath.guardian, brightpath.student_guardian, brightpath.student_rate,
        brightpath.tutoring_session, brightpath.session_reschedule, brightpath.session_participant,
        brightpath.progress_note, brightpath.legacy_exclusion, brightpath.audit_log;

-- Row counts
SELECT 'staff_user' AS table_name, count(*) AS rows FROM brightpath.staff_user
UNION ALL SELECT 'tutor',               count(*) FROM brightpath.tutor
UNION ALL SELECT 'subject',             count(*) FROM brightpath.subject
UNION ALL SELECT 'tutor_subject',       count(*) FROM brightpath.tutor_subject
UNION ALL SELECT 'student',             count(*) FROM brightpath.student
UNION ALL SELECT 'guardian',            count(*) FROM brightpath.guardian
UNION ALL SELECT 'student_guardian',    count(*) FROM brightpath.student_guardian
UNION ALL SELECT 'student_rate',        count(*) FROM brightpath.student_rate
UNION ALL SELECT 'tutoring_session',    count(*) FROM brightpath.tutoring_session
UNION ALL SELECT 'session_reschedule',  count(*) FROM brightpath.session_reschedule
UNION ALL SELECT 'session_participant', count(*) FROM brightpath.session_participant
UNION ALL SELECT 'progress_note',       count(*) FROM brightpath.progress_note
UNION ALL SELECT 'legacy_exclusion',    count(*) FROM brightpath.legacy_exclusion
UNION ALL SELECT 'audit_log',           count(*) FROM brightpath.audit_log;
