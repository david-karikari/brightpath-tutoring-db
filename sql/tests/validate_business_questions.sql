-- Bright Path Tutoring Centre - checks on the data behind the business questions
-- Run from the project folder: psql -h localhost -U postgres -d brightpath_tutoring -f sql/tests/validate_business_questions.sql

SET search_path TO brightpath;

-- V1 February sessions by status and attendance (every session counted once)
-- Expected: the session total equals the participation total for one-to-one sessions
SELECT ts.status                                   AS session_status,
       sp.attendance_status,
       count(DISTINCT ts.tutoring_session_id)      AS sessions,
       count(*)                                    AS participations
FROM tutoring_session AS ts
JOIN session_participant AS sp ON sp.tutoring_session_id = ts.tutoring_session_id
WHERE ts.scheduled_start >= TIMESTAMPTZ '2025-02-01 00:00 Africa/Accra'
  AND ts.scheduled_start <  TIMESTAMPTZ '2025-03-01 00:00 Africa/Accra'
GROUP BY ts.status, sp.attendance_status
ORDER BY ts.status, sp.attendance_status;

-- V2 Sessions outside February, and the first and last session dates
-- Expected: 0 outside February
SELECT count(*) FILTER (WHERE ts.scheduled_start <  TIMESTAMPTZ '2025-02-01 00:00 Africa/Accra'
                           OR ts.scheduled_start >= TIMESTAMPTZ '2025-03-01 00:00 Africa/Accra') AS outside_february,
       min(ts.scheduled_start AT TIME ZONE 'Africa/Accra')                                         AS first_session,
       max(ts.scheduled_start AT TIME ZONE 'Africa/Accra')                                         AS last_session
FROM tutoring_session AS ts;

-- V3 Held sessions without participants, and without an attended participant
-- Expected: 0 without participants
SELECT count(*) FILTER (WHERE NOT EXISTS (SELECT 1 FROM session_participant AS sp
                                          WHERE sp.tutoring_session_id = ts.tutoring_session_id)) AS held_without_participants,
       count(*) FILTER (WHERE NOT EXISTS (SELECT 1 FROM session_participant AS sp
                                          WHERE sp.tutoring_session_id = ts.tutoring_session_id
                                            AND sp.attendance_status = 'ATTENDED'))               AS held_without_attendance
FROM tutoring_session AS ts
WHERE ts.status = 'HELD';

-- V4 Attended participations with no billed rate, or a billed rate that is not the rate in force on the session's date
-- Expected: 0 and 0
WITH attended AS (
    SELECT sp.tutoring_session_id,
           sp.student_id,
           sp.applied_student_rate_id,
           sp.applied_hourly_rate_ghs,
           (ts.scheduled_start AT TIME ZONE 'Africa/Accra')::date AS session_date
    FROM session_participant AS sp
    JOIN tutoring_session AS ts ON ts.tutoring_session_id = sp.tutoring_session_id
    WHERE sp.attendance_status = 'ATTENDED'
),
rate_in_force AS (
    SELECT DISTINCT ON (a.tutoring_session_id, a.student_id)
           a.tutoring_session_id,
           a.student_id,
           r.student_rate_id,
           r.hourly_rate_ghs
    FROM attended AS a
    JOIN student_rate AS r ON r.student_id = a.student_id AND r.effective_from <= a.session_date
    ORDER BY a.tutoring_session_id, a.student_id, r.effective_from DESC
)
SELECT count(*) FILTER (WHERE a.applied_hourly_rate_ghs IS NULL)                  AS attended_without_rate,
       count(*) FILTER (WHERE rif.student_rate_id IS DISTINCT FROM a.applied_student_rate_id
                           OR rif.hourly_rate_ghs IS DISTINCT FROM a.applied_hourly_rate_ghs) AS rate_not_in_force
FROM attended AS a
LEFT JOIN rate_in_force AS rif
       ON rif.tutoring_session_id = a.tutoring_session_id
      AND rif.student_id = a.student_id;

-- V5 Revenue cross-check: billed rate against the current rate
-- Expected: the two totals differ, because rates changed on 15 February
SELECT sum(round(sp.applied_hourly_rate_ghs * ts.duration_minutes / 60.0, 2)) AS revenue_at_billed_rate,
       sum(round(cur.hourly_rate_ghs * ts.duration_minutes / 60.0, 2))        AS revenue_if_current_rate_used
FROM session_participant AS sp
JOIN tutoring_session AS ts ON ts.tutoring_session_id = sp.tutoring_session_id
JOIN LATERAL (SELECT r.hourly_rate_ghs
              FROM student_rate AS r
              WHERE r.student_id = sp.student_id
              ORDER BY r.effective_from DESC
              LIMIT 1) AS cur ON true
WHERE ts.status = 'HELD'
  AND sp.attendance_status = 'ATTENDED'
  AND ts.scheduled_start >= TIMESTAMPTZ '2025-02-01 00:00 Africa/Accra'
  AND ts.scheduled_start <  TIMESTAMPTZ '2025-03-01 00:00 Africa/Accra';

-- V6 monthly_tutor_summary against Q1: sessions delivered per tutor in February
-- Expected: PASS (every tutor has one row, and the view agrees with the Q1 rule for each)
WITH q1 AS (
    SELECT t.tutor_id,
           count(ts.tutoring_session_id) FILTER (
               WHERE ts.status = 'HELD'
                 AND EXISTS (SELECT 1 FROM session_participant AS sp
                             WHERE sp.tutoring_session_id = ts.tutoring_session_id
                               AND sp.attendance_status = 'ATTENDED')) AS delivered
    FROM tutor AS t
    LEFT JOIN tutoring_session AS ts
           ON ts.tutor_id = t.tutor_id
          AND ts.scheduled_start >= TIMESTAMPTZ '2025-02-01 00:00 Africa/Accra'
            AND ts.scheduled_start <  TIMESTAMPTZ '2025-03-01 00:00 Africa/Accra'
    GROUP BY t.tutor_id
),
view_february AS (
    SELECT tutor_id, sessions_delivered FROM monthly_tutor_summary WHERE month = DATE '2025-02-01'
)
SELECT count(*) FILTER (WHERE v.tutor_id IS NULL OR q1.tutor_id IS NULL
                           OR v.sessions_delivered <> q1.delivered)  AS tutors_disagreeing,
       CASE WHEN count(*) FILTER (WHERE v.tutor_id IS NULL OR q1.tutor_id IS NULL
                                     OR v.sessions_delivered <> q1.delivered) = 0
            THEN 'PASS' ELSE 'FAIL' END                              AS result
FROM view_february AS v
FULL JOIN q1 ON q1.tutor_id = v.tutor_id;

-- V7 monthly_tutor_summary against Q2: February revenue
-- Expected: PASS (both totals 2100.00, one row per tutor)
WITH totals AS (
    SELECT (SELECT sum(revenue_ghs) FROM monthly_tutor_summary WHERE month = DATE '2025-02-01') AS view_revenue_ghs,
           (SELECT sum(round(sp.applied_hourly_rate_ghs * ts.duration_minutes / 60.0, 2))
            FROM session_participant AS sp
            JOIN tutoring_session AS ts ON ts.tutoring_session_id = sp.tutoring_session_id
            WHERE ts.status = 'HELD'
              AND sp.attendance_status = 'ATTENDED'
              AND ts.scheduled_start >= TIMESTAMPTZ '2025-02-01 00:00 Africa/Accra'
            AND ts.scheduled_start <  TIMESTAMPTZ '2025-03-01 00:00 Africa/Accra')                                                                  AS q2_revenue_ghs,
           (SELECT count(*) FROM monthly_tutor_summary WHERE month = DATE '2025-02-01')    AS tutor_rows,
           (SELECT count(*) FROM tutor)                                                    AS tutors
)
SELECT view_revenue_ghs, q2_revenue_ghs, tutor_rows,
       CASE WHEN view_revenue_ghs = q2_revenue_ghs AND tutor_rows = tutors THEN 'PASS' ELSE 'FAIL' END AS result
FROM totals;

-- V8 monthly_tutor_summary hours, no-shows, cancellations and open sessions in February
-- Expected: PASS (the view's totals equal the same counts taken straight from the sessions)
WITH direct AS (
    SELECT round(coalesce(sum(ts.duration_minutes) FILTER (
               WHERE ts.status = 'HELD'
                 AND EXISTS (SELECT 1 FROM session_participant AS sp
                             WHERE sp.tutoring_session_id = ts.tutoring_session_id
                               AND sp.attendance_status = 'ATTENDED')), 0) / 60.0, 2)      AS hours,
           count(*) FILTER (WHERE ts.status = 'CANCELLED')                                 AS cancelled,
           count(*) FILTER (WHERE ts.status = 'SCHEDULED')                                 AS still_scheduled,
           (SELECT count(*) FROM session_participant AS sp
            JOIN tutoring_session AS t2 ON t2.tutoring_session_id = sp.tutoring_session_id
            WHERE sp.attendance_status = 'NO_SHOW'
              AND t2.scheduled_start >= TIMESTAMPTZ '2025-02-01 00:00 Africa/Accra'
              AND t2.scheduled_start <  TIMESTAMPTZ '2025-03-01 00:00 Africa/Accra')       AS no_shows
    FROM tutoring_session AS ts
    WHERE ts.scheduled_start >= TIMESTAMPTZ '2025-02-01 00:00 Africa/Accra'
            AND ts.scheduled_start <  TIMESTAMPTZ '2025-03-01 00:00 Africa/Accra'
),
from_view AS (
    SELECT sum(hours_delivered)          AS hours,
           sum(sessions_cancelled)       AS cancelled,
           sum(sessions_still_scheduled) AS still_scheduled,
           sum(student_no_shows)         AS no_shows
    FROM monthly_tutor_summary
    WHERE month = DATE '2025-02-01'
)
SELECT v.hours, d.hours AS direct_hours, v.cancelled, d.cancelled AS direct_cancelled,
       v.still_scheduled, d.still_scheduled AS direct_still_scheduled, v.no_shows, d.no_shows AS direct_no_shows,
       CASE WHEN (v.hours, v.cancelled, v.still_scheduled, v.no_shows)
               = (d.hours, d.cancelled, d.still_scheduled, d.no_shows)
            THEN 'PASS' ELSE 'FAIL' END AS result
FROM from_view AS v CROSS JOIN direct AS d;
