-- Bright Path Tutoring Centre - business questions (February 2025)

SET search_path TO brightpath;

-- Q1 Sessions delivered per tutor in February 2025
-- Note: delivered = HELD with at least one student ATTENDED; LEFT JOIN keeps tutors with none.
WITH delivered_session AS (
    SELECT ts.tutoring_session_id,
           ts.tutor_id
    FROM tutoring_session AS ts
    WHERE ts.status = 'HELD'
      AND ts.scheduled_start >= TIMESTAMPTZ '2025-02-01 00:00 Africa/Accra'
      AND ts.scheduled_start <  TIMESTAMPTZ '2025-03-01 00:00 Africa/Accra'
      AND EXISTS (SELECT 1
                  FROM session_participant AS sp
                  WHERE sp.tutoring_session_id = ts.tutoring_session_id
                    AND sp.attendance_status = 'ATTENDED')
)
SELECT t.full_name                       AS tutor,
       count(ds.tutoring_session_id)     AS sessions_delivered
FROM tutor AS t
LEFT JOIN delivered_session AS ds ON ds.tutor_id = t.tutor_id
GROUP BY t.tutor_id, t.full_name
ORDER BY sessions_delivered DESC, tutor;

-- Q2 Revenue by subject in February 2025
-- Note: each attended student is charged the rate in force on the session's date, stored when attendance was recorded.
WITH billed_participation AS (
    SELECT ts.subject_id,
           round(sp.applied_hourly_rate_ghs * ts.duration_minutes / 60.0, 2) AS charge_ghs
    FROM tutoring_session AS ts
    JOIN session_participant AS sp ON sp.tutoring_session_id = ts.tutoring_session_id
    WHERE ts.status = 'HELD'
      AND sp.attendance_status = 'ATTENDED'
      AND ts.scheduled_start >= TIMESTAMPTZ '2025-02-01 00:00 Africa/Accra'
      AND ts.scheduled_start <  TIMESTAMPTZ '2025-03-01 00:00 Africa/Accra'
)
SELECT s.subject_name                        AS subject,
       count(bp.subject_id)                  AS billed_participations,
       coalesce(sum(bp.charge_ghs), 0.00)    AS revenue_ghs
FROM subject AS s
LEFT JOIN billed_participation AS bp ON bp.subject_id = s.subject_id
GROUP BY s.subject_id, s.subject_name
ORDER BY revenue_ghs DESC, subject;

-- Q3 Students with two or more missed sessions in February 2025
-- Note: missed = no-show, withdrawal or cancelled session; reschedules are not counted; slipping = 2 or more.
WITH february_participation AS (
    SELECT sp.student_id,
           sp.attendance_status,
           ts.status             AS session_status,
           ts.cancellation_party
    FROM session_participant AS sp
    JOIN tutoring_session AS ts ON ts.tutoring_session_id = sp.tutoring_session_id
    WHERE ts.scheduled_start >= TIMESTAMPTZ '2025-02-01 00:00 Africa/Accra'
      AND ts.scheduled_start <  TIMESTAMPTZ '2025-03-01 00:00 Africa/Accra'
),
february_reschedule AS (
    SELECT sp.student_id,
           count(*) AS reschedules
    FROM session_reschedule AS sr
    JOIN tutoring_session AS ts ON ts.tutoring_session_id = sr.tutoring_session_id
    JOIN session_participant AS sp ON sp.tutoring_session_id = sr.tutoring_session_id
    WHERE ts.scheduled_start >= TIMESTAMPTZ '2025-02-01 00:00 Africa/Accra'
      AND ts.scheduled_start <  TIMESTAMPTZ '2025-03-01 00:00 Africa/Accra'
    GROUP BY sp.student_id
),
attendance_count AS (
    SELECT st.student_id,
           st.full_name,
           count(fp.student_id) AS february_bookings,
           count(*) FILTER (WHERE fp.attendance_status = 'ATTENDED')  AS attended,
           count(*) FILTER (WHERE fp.attendance_status = 'NO_SHOW')   AS no_shows,
           count(*) FILTER (WHERE fp.attendance_status = 'WITHDRAWN') AS withdrawals,
           count(*) FILTER (WHERE fp.session_status = 'CANCELLED'
                              AND fp.cancellation_party = 'STUDENT_FAMILY')       AS cancelled_by_family,
           count(*) FILTER (WHERE fp.session_status = 'CANCELLED'
                              AND fp.cancellation_party IN ('TUTOR', 'CENTRE'))   AS cancelled_by_tutor_or_centre,
           count(*) FILTER (WHERE fp.session_status = 'CANCELLED'
                              AND fp.cancellation_party = 'UNKNOWN')              AS cancelled_party_unknown,
           count(*) FILTER (WHERE fp.attendance_status IN ('NO_SHOW', 'WITHDRAWN')
                               OR fp.session_status = 'CANCELLED')                AS missed_all_cancellations,
           count(*) FILTER (WHERE fp.attendance_status IN ('NO_SHOW', 'WITHDRAWN')
                               OR (fp.session_status = 'CANCELLED'
                                   AND fp.cancellation_party = 'STUDENT_FAMILY')) AS missed_family_cancellations_only
    FROM student AS st
    LEFT JOIN february_participation AS fp ON fp.student_id = st.student_id
    GROUP BY st.student_id, st.full_name
)
SELECT ac.full_name                          AS student,
       ac.february_bookings,
       ac.attended,
       ac.no_shows,
       ac.withdrawals,
       ac.cancelled_by_family,
       ac.cancelled_by_tutor_or_centre,
       ac.cancelled_party_unknown,
       coalesce(fr.reschedules, 0)           AS reschedules_not_counted,
       ac.missed_all_cancellations,
       ac.missed_family_cancellations_only,
       ac.missed_all_cancellations >= 2      AS slipping
FROM attendance_count AS ac
LEFT JOIN february_reschedule AS fr ON fr.student_id = ac.student_id
ORDER BY ac.missed_all_cancellations DESC, student;

-- Q4 History of Abena Osei's Science session held on 19 February 2025
-- Note: original booking and each reschedule in order, then the rate billed on the day it took place.
WITH disputed_session AS (
    SELECT ts.tutoring_session_id,
           ts.scheduled_start,
           ts.duration_minutes,
           ts.status,
           sp.student_id,
           sp.attendance_status,
           sp.applied_student_rate_id,
           sp.applied_hourly_rate_ghs
    FROM tutoring_session AS ts
    JOIN subject AS su              ON su.subject_id = ts.subject_id
    JOIN session_participant AS sp  ON sp.tutoring_session_id = ts.tutoring_session_id
    JOIN student AS st              ON st.student_id = sp.student_id
    WHERE st.full_name = 'Abena Osei'
      AND su.subject_name = 'Science'
      AND ts.status = 'HELD'
      AND ts.scheduled_start >= TIMESTAMPTZ '2025-02-19 00:00 Africa/Accra'
      AND ts.scheduled_start <  TIMESTAMPTZ '2025-02-20 00:00 Africa/Accra'
),
original_booking AS (
    SELECT ds.tutoring_session_id,
           coalesce(sr.previous_start, ds.scheduled_start)              AS original_start,
           coalesce(sr.previous_duration_minutes, ds.duration_minutes)  AS original_duration
    FROM disputed_session AS ds
    LEFT JOIN session_reschedule AS sr
           ON sr.tutoring_session_id = ds.tutoring_session_id
          AND sr.sequence_no = 1
)
SELECT 0                                                                  AS step,
       'Originally booked'                                                AS event,
       NULL                                                               AS moved_from,
       to_char(ob.original_start AT TIME ZONE 'Africa/Accra', 'YYYY-MM-DD HH24:MI') AS slot,
       ob.original_duration                                               AS duration_minutes,
       NULL                                                               AS requested_by,
       NULL                                                               AS reason,
       NULL                                                               AS recorded_by,
       NULL                                                               AS session_status,
       NULL::numeric                                                      AS billed_rate_ghs,
       NULL::date                                                         AS rate_effective_from,
       NULL::numeric                                                      AS charge_ghs
FROM original_booking AS ob
UNION ALL
SELECT sr.sequence_no,
       'Rescheduled',
       to_char(sr.previous_start AT TIME ZONE 'Africa/Accra', 'YYYY-MM-DD HH24:MI'),
       to_char(sr.new_start AT TIME ZONE 'Africa/Accra', 'YYYY-MM-DD HH24:MI'),
       sr.new_duration_minutes,
       CASE WHEN sr.requested_by_party = 'UNKNOWN' THEN 'not recorded' ELSE sr.requested_by_party END,
       coalesce(sr.reason, 'not recorded'),
       CASE WHEN su.role = 'SYSTEM' THEN 'not recorded (legacy import)' ELSE su.full_name END,
       NULL,
       NULL,
       NULL,
       NULL
FROM disputed_session AS ds
JOIN session_reschedule AS sr ON sr.tutoring_session_id = ds.tutoring_session_id
JOIN staff_user AS su         ON su.staff_user_id = sr.rescheduled_by
UNION ALL
SELECT (SELECT count(*) FROM session_reschedule AS sr
        WHERE sr.tutoring_session_id = ds.tutoring_session_id) + 1,
       'Took place',
       NULL,
       to_char(ds.scheduled_start AT TIME ZONE 'Africa/Accra', 'YYYY-MM-DD HH24:MI'),
       ds.duration_minutes,
       NULL,
       NULL,
       NULL,
       ds.status || ' / ' || ds.attendance_status,
       ds.applied_hourly_rate_ghs,
       r.effective_from,
       round(ds.applied_hourly_rate_ghs * ds.duration_minutes / 60.0, 2)
FROM disputed_session AS ds
JOIN student_rate AS r ON r.student_rate_id = ds.applied_student_rate_id
ORDER BY step;

-- Q5 Kojo Mensah's hourly rate on 10 February 2025
-- Note: the rate in force is the latest effective_from on or before the date.
WITH rate_period AS (
    SELECT st.full_name,
           r.effective_from,
           r.hourly_rate_ghs,
           r.change_reason,
           lead(r.effective_from)  OVER (PARTITION BY r.student_id ORDER BY r.effective_from) AS next_change_from,
           lead(r.hourly_rate_ghs) OVER (PARTITION BY r.student_id ORDER BY r.effective_from) AS next_rate_ghs
    FROM student_rate AS r
    JOIN student AS st ON st.student_id = r.student_id
    WHERE st.full_name = 'Kojo Mensah'
)
SELECT rp.full_name          AS student,
       DATE '2025-02-10'     AS on_date,
       rp.hourly_rate_ghs,
       rp.effective_from     AS in_force_from,
       rp.change_reason,
       rp.next_change_from,
       rp.next_rate_ghs
FROM rate_period AS rp
WHERE rp.effective_from <= DATE '2025-02-10'
  AND (rp.next_change_from IS NULL OR rp.next_change_from > DATE '2025-02-10');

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
