-- Bright Path Tutoring Centre - migrated data checks

SET search_path TO brightpath, public;

WITH
src AS (
    SELECT session_id::integer AS session_id, student_name::text AS student_name, tutor::text AS tutor,
           subject::text AS subject, status::text AS status, duration_min::integer AS duration_min,
           scheduled_for::timestamp AT TIME ZONE 'Africa/Accra'    AS scheduled_start,
           rescheduled_from::timestamp AT TIME ZONE 'Africa/Accra' AS rescheduled_from,
           hourly_rate_ghs::numeric AS export_rate, progress_notes::text AS progress_notes
    FROM raw_brightpath.sessions
),
listed_pair AS (
    SELECT DISTINCT t.tutor::text AS tutor, btrim(s.subject) AS subject
    FROM raw_brightpath.tutors t
    CROSS JOIN LATERAL unnest(string_to_array(t.subjects::text, ';')) AS s(subject)
),
prod AS (
    SELECT ts.*, t.full_name AS tutor, su.subject_name AS subject, st.full_name AS student_name,
           sp.attendance_status, sp.applied_student_rate_id, sp.applied_hourly_rate_ghs, sp.student_id
    FROM tutoring_session ts
    JOIN tutor t                ON t.tutor_id = ts.tutor_id
    JOIN subject su             ON su.subject_id = ts.subject_id
    JOIN session_participant sp ON sp.tutoring_session_id = ts.tutoring_session_id
    JOIN student st             ON st.student_id = sp.student_id
),
final_row AS (
    SELECT p.tutoring_session_id,
           coalesce((SELECT s.session_id FROM src s
                     JOIN session_reschedule r ON r.tutoring_session_id = p.tutoring_session_id
                                              AND r.new_start = s.scheduled_start
                     WHERE s.student_name = p.student_name
                     ORDER BY r.sequence_no DESC LIMIT 1),
                    p.tutoring_session_id) AS source_id
    FROM prod p
),
checks (check_no, check_name, expected, actual) AS (

    SELECT 1, 'raw staging data untouched (sessions / rate_changes / tutors rows)', '41 / 2 / 4',
           (SELECT count(*) FROM raw_brightpath.sessions) || ' / ' || (SELECT count(*) FROM raw_brightpath.rate_changes)
           || ' / ' || (SELECT count(*) FROM raw_brightpath.tutors)

    UNION ALL SELECT 2, 'staff users (legacy import + centre manager)', '2', (SELECT count(*)::text FROM staff_user)
    UNION ALL SELECT 3, 'tutors', '4', (SELECT count(*)::text FROM tutor)
    UNION ALL SELECT 4, 'subjects', '4', (SELECT count(*)::text FROM subject)
    UNION ALL SELECT 5, 'students = distinct student names in the export', (SELECT count(DISTINCT student_name)::text FROM src),
                        (SELECT count(*)::text FROM student)
    UNION ALL SELECT 6, 'guardians (one per distinct contact, email ignoring case)', '7', (SELECT count(*)::text FROM guardian)
    UNION ALL SELECT 7, 'sessions = 41 rows - 2 reschedule rows - 1 excluded', '38', (SELECT count(*)::text FROM tutoring_session)
    UNION ALL SELECT 8, 'participants (one per session)', '38', (SELECT count(*)::text FROM session_participant)
    UNION ALL SELECT 9, 'progress notes = 21 in the export - 1 on excluded session 40', '20', (SELECT count(*)::text FROM progress_note)

    UNION ALL SELECT 10, 'source session ids NOT migrated as sessions', '37, 38, 40',
        (SELECT string_agg(session_id::text, ', ' ORDER BY session_id) FROM src
         WHERE session_id NOT IN (SELECT tutoring_session_id FROM tutoring_session))
    UNION ALL SELECT 11, 'source rows 37 and 38 are reschedules of session 36', '2',
        (SELECT count(*)::text FROM src s JOIN session_reschedule r
              ON r.tutoring_session_id = 36 AND r.new_start = s.scheduled_start AND r.previous_start = s.rescheduled_from
         WHERE s.session_id IN (37, 38))
    UNION ALL SELECT 12, 'excluded double booking: session 40 absent, session 39 present and HELD', 'true',
        (NOT EXISTS (SELECT 1 FROM tutoring_session WHERE tutoring_session_id = 40)
         AND EXISTS (SELECT 1 FROM tutoring_session WHERE tutoring_session_id = 39 AND status = 'HELD'))::text

    UNION ALL SELECT 13, 'sessions whose student, tutor, subject, time or duration differ from the source', '0',
        (SELECT count(*)::text FROM prod p JOIN final_row f USING (tutoring_session_id) JOIN src s ON s.session_id = f.source_id
         WHERE (p.student_name, p.tutor, p.subject, p.scheduled_start, p.duration_minutes)
               IS DISTINCT FROM (s.student_name, s.tutor, s.subject, s.scheduled_start, s.duration_min))
    UNION ALL SELECT 14, 'sessions whose status/attendance do not follow the mapping in MODEL.md 6.6', '0',
        (SELECT count(*)::text FROM prod p JOIN final_row f USING (tutoring_session_id) JOIN src s ON s.session_id = f.source_id
         WHERE (s.status, p.status, p.attendance_status) NOT IN
               (('COMPLETED', 'HELD', 'ATTENDED'), ('NO_SHOW', 'HELD', 'NO_SHOW'), ('CANCELLED', 'CANCELLED', 'BOOKED')))
    UNION ALL SELECT 15, 'session status counts (HELD / CANCELLED)', '36 / 2',
        (SELECT count(*) FILTER (WHERE status = 'HELD') || ' / ' || count(*) FILTER (WHERE status = 'CANCELLED') FROM tutoring_session)
    UNION ALL SELECT 16, 'attendance counts (ATTENDED / NO_SHOW / BOOKED)', '32 / 4 / 2',
        (SELECT count(*) FILTER (WHERE attendance_status = 'ATTENDED') || ' / ' || count(*) FILTER (WHERE attendance_status = 'NO_SHOW')
                || ' / ' || count(*) FILTER (WHERE attendance_status = 'BOOKED') FROM session_participant)
    UNION ALL SELECT 17, 'cancelled sessions: ids, party UNKNOWN, recorded by the legacy import actor', '15, 34',
        (SELECT string_agg(tutoring_session_id::text, ', ' ORDER BY tutoring_session_id) FROM tutoring_session
         WHERE status = 'CANCELLED' AND cancellation_party = 'UNKNOWN' AND cancelled_by = 1)

    UNION ALL SELECT 18, 'CONFIRMED pairs not exactly the tutors.csv list', '0',
        (SELECT count(*)::text FROM (
            (SELECT t.full_name, s.subject_name FROM tutor_subject x JOIN tutor t USING (tutor_id) JOIN subject s USING (subject_id)
             WHERE x.qualification_status = 'CONFIRMED'
             EXCEPT SELECT tutor, subject FROM listed_pair)
            UNION ALL
            (SELECT tutor, subject FROM listed_pair
             EXCEPT SELECT t.full_name, s.subject_name FROM tutor_subject x JOIN tutor t USING (tutor_id) JOIN subject s USING (subject_id)
             WHERE x.qualification_status = 'CONFIRMED')) d)
    UNION ALL SELECT 19, 'UNVERIFIED pairs (seen only in sessions)',
        'Mr Adjei-English, Mr Adjei-French, Mr Tetteh-English, Mr Tetteh-French, Ms Bonsu-Science',
        (SELECT string_agg(t.full_name || '-' || s.subject_name, ', ' ORDER BY t.full_name, s.subject_name)
         FROM tutor_subject x JOIN tutor t USING (tutor_id) JOIN subject s USING (subject_id)
         WHERE x.qualification_status = 'UNVERIFIED')
    UNION ALL SELECT 20, 'sessions on UNVERIFIED pairs (the 18 tutor-subject mismatches)', '18',
        (SELECT count(*)::text FROM tutoring_session ts JOIN tutor_subject x USING (tutor_id, subject_id)
         WHERE x.qualification_status = 'UNVERIFIED')

    UNION ALL SELECT 21, 'students with exactly one guardian, marked primary', '7',
        (SELECT count(*)::text FROM (SELECT student_id FROM student_guardian GROUP BY student_id
                                     HAVING count(*) = 1 AND bool_and(is_primary_contact)) x)
    UNION ALL SELECT 22, 'Fiifi Tetteh''s guardian: one record, email in lower case (row 41 had upper case)', '1 / tetteh.g@example.com',
        (SELECT count(*) || ' / ' || min(g.email) FROM guardian g JOIN student_guardian sg USING (guardian_id)
         JOIN student s USING (student_id) WHERE s.full_name = 'Fiifi Tetteh')

    UNION ALL SELECT 23, 'opening rates on 2025-02-01 (one per student) / logged changes', '7 / 2',
        (SELECT count(*) FILTER (WHERE effective_from = '2025-02-01') || ' / ' || count(*) FILTER (WHERE effective_from <> '2025-02-01')
         FROM student_rate)
    UNION ALL SELECT 24, 'logged changes as in rate_changes.csv, authorized by the centre manager',
        'Abena Osei 50.00->60.00 from 2025-02-15; Kojo Mensah 60.00->70.00 from 2025-02-15',
        (SELECT string_agg(st.full_name || ' ' || o.hourly_rate_ghs || '->' || n.hourly_rate_ghs || ' from ' || n.effective_from,
                           '; ' ORDER BY st.full_name)
         FROM student_rate n
         JOIN student st ON st.student_id = n.student_id
         JOIN student_rate o ON o.student_id = n.student_id AND o.effective_from = '2025-02-01'
         WHERE n.effective_from <> '2025-02-01' AND n.authorized_by = 2)
    UNION ALL SELECT 25, 'attended sessions whose billed rate is not the rate in force on the Accra date', '0',
        (SELECT count(*)::text FROM prod p
         WHERE p.attendance_status = 'ATTENDED'
           AND NOT EXISTS (
               SELECT 1 FROM student_rate r
               WHERE r.student_rate_id = p.applied_student_rate_id
                 AND r.hourly_rate_ghs = p.applied_hourly_rate_ghs
                 AND r.effective_from = (SELECT max(r2.effective_from) FROM student_rate r2
                                         WHERE r2.student_id = p.student_id
                                           AND r2.effective_from <= (p.scheduled_start AT TIME ZONE 'Africa/Accra')::date)))
    UNION ALL SELECT 26, 'attended sessions billed differently from the export''s rate column (expected: before 15 Feb)', '3, 6, 9, 12, 14',
        (SELECT string_agg(p.tutoring_session_id::text, ', ' ORDER BY p.tutoring_session_id)
         FROM prod p JOIN final_row f USING (tutoring_session_id) JOIN src s ON s.session_id = f.source_id
         WHERE p.attendance_status = 'ATTENDED' AND p.applied_hourly_rate_ghs <> s.export_rate)
    UNION ALL SELECT 27, 'non-attended participants carry no billed rate', '0',
        (SELECT count(*)::text FROM session_participant
         WHERE attendance_status <> 'ATTENDED' AND (applied_student_rate_id IS NOT NULL OR applied_hourly_rate_ghs IS NOT NULL))

    UNION ALL SELECT 28, 'session 36 history: moves and its final slot',
        '1: 2025-02-12 18:00 -> 2025-02-13 18:00; 2: 2025-02-13 18:00 -> 2025-02-19 18:00; now 2025-02-19 18:00 HELD',
        (SELECT string_agg(sequence_no || ': ' || to_char(previous_start AT TIME ZONE 'Africa/Accra', 'YYYY-MM-DD HH24:MI')
                           || ' -> ' || to_char(new_start AT TIME ZONE 'Africa/Accra', 'YYYY-MM-DD HH24:MI'), '; ' ORDER BY sequence_no)
         FROM session_reschedule WHERE tutoring_session_id = 36)
        || '; now ' || (SELECT to_char(scheduled_start AT TIME ZONE 'Africa/Accra', 'YYYY-MM-DD HH24:MI') || ' ' || status
                        FROM tutoring_session WHERE tutoring_session_id = 36)
    UNION ALL SELECT 29, 'session 36 (the disputed bill) billed at the rate on the day it took place', '60.00',
        (SELECT applied_hourly_rate_ghs::text FROM session_participant WHERE tutoring_session_id = 36)

    UNION ALL SELECT 30, 'notes whose text differs from the source row', '0',
        (SELECT count(*)::text FROM progress_note n JOIN final_row f USING (tutoring_session_id) JOIN src s ON s.session_id = f.source_id
         WHERE n.note_text IS DISTINCT FROM s.progress_notes)
    UNION ALL SELECT 31, 'source notes not migrated', '40',
        (SELECT string_agg(s.session_id::text, ', ') FROM src s
         WHERE s.progress_notes IS NOT NULL
           AND NOT EXISTS (SELECT 1 FROM progress_note n JOIN final_row f USING (tutoring_session_id) WHERE f.source_id = s.session_id))
    UNION ALL SELECT 32, 'notes on a participation that is not ATTENDED', '0',
        (SELECT count(*)::text FROM progress_note n JOIN session_participant sp USING (tutoring_session_id, student_id)
         WHERE sp.attendance_status <> 'ATTENDED')

    UNION ALL SELECT 33, 'overlapping live sessions for the same tutor', '0',
        (SELECT count(*)::text FROM tutoring_session a JOIN tutoring_session b
              ON a.tutor_id = b.tutor_id AND a.tutoring_session_id < b.tutoring_session_id
             AND session_slot(a.scheduled_start, a.duration_minutes) && session_slot(b.scheduled_start, b.duration_minutes)
         WHERE a.status IN ('SCHEDULED', 'HELD') AND b.status IN ('SCHEDULED', 'HELD'))
    UNION ALL SELECT 34, 'foreign keys and checks not validated', '0',
        (SELECT count(*)::text FROM pg_constraint WHERE connamespace = 'brightpath'::regnamespace AND NOT convalidated)
    UNION ALL SELECT 35, 'duplicate students (name) or guardians (email)', '0',
        ((SELECT count(*) FROM (SELECT full_name FROM student GROUP BY full_name HAVING count(*) > 1) x)
         + (SELECT count(*) FROM (SELECT lower(email) FROM guardian GROUP BY lower(email) HAVING count(*) > 1) y))::text
    UNION ALL SELECT 36, 'audit entries in the import transaction not made by the legacy import actor', '0',
        (SELECT count(*)::text FROM audit_log
         WHERE changed_by <> 1 AND changed_at = (SELECT min(changed_at) FROM audit_log))
    UNION ALL SELECT 37, 'audit entries exist for every migrated session', '38',
        (SELECT count(DISTINCT entity_key)::text FROM audit_log WHERE entity_name = 'tutoring_session' AND action = 'INSERT')
    UNION ALL SELECT 38, 'id counters behind the migrated ids (a new row would clash)', '0',
        (SELECT count(*)::text FROM (VALUES
            ('staff_user_id_seq',          (SELECT max(staff_user_id) FROM staff_user)),
            ('tutor_tutor_id_seq',         (SELECT max(tutor_id) FROM tutor)),
            ('subject_subject_id_seq',     (SELECT max(subject_id) FROM subject)),
            ('student_student_id_seq',     (SELECT max(student_id) FROM student)),
            ('guardian_guardian_id_seq',   (SELECT max(guardian_id) FROM guardian)),
            ('student_rate_student_rate_id_seq', (SELECT max(student_rate_id) FROM student_rate)),
            ('tutoring_session_tutoring_session_id_seq', (SELECT max(tutoring_session_id) FROM tutoring_session))) v(seq, max_id)
         JOIN pg_sequences ps ON ps.schemaname = 'brightpath' AND ps.sequencename = v.seq
         WHERE coalesce(ps.last_value, 0) < v.max_id)
    UNION ALL SELECT 39, 'excluded source rows kept for review (session 40)', 'sessions.csv:40',
        (SELECT string_agg(source_file || ':' || source_key, ',' ORDER BY source_key) FROM legacy_exclusion)
    UNION ALL SELECT 40, 'progress notes without an audit entry (migrated notes excused only if loaded before the notes audit)', '0',
        (SELECT count(*)::text FROM progress_note AS pn
         WHERE NOT EXISTS (SELECT 1 FROM audit_log AS a
                           WHERE a.entity_name = 'progress_note' AND a.action = 'INSERT'
                             AND (a.entity_key::jsonb ->> 'progress_note_id')::bigint = pn.progress_note_id)
           AND NOT (pn.tutoring_session_id IN (SELECT session_id::bigint FROM raw_brightpath.sessions)
                    AND NOT EXISTS (SELECT 1 FROM audit_log AS a
                                    WHERE a.entity_name = 'progress_note' AND a.changed_by = 1)))
)
SELECT check_no, CASE WHEN expected = actual THEN 'PASS' ELSE 'FAIL' END AS result,
       check_name, expected, actual
FROM checks
ORDER BY (expected = actual), check_no;
