-- Bright Path Tutoring Centre - query plans for the performance analysis
-- Run in psql from the project folder: \i sql/performance/explain_queries.sql

SET search_path TO brightpath;

-- Q1 Sessions delivered per tutor in February 2025
EXPLAIN (ANALYZE, BUFFERS)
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
EXPLAIN (ANALYZE, BUFFERS)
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
EXPLAIN (ANALYZE, BUFFERS)
WITH february_participation AS (
    SELECT sp.student_id,
           sp.attendance_status,
           ts.status AS session_status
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
    SELECT st.full_name,
           st.student_id,
           count(*) FILTER (WHERE fp.attendance_status IN ('NO_SHOW', 'WITHDRAWN')
                               OR fp.session_status = 'CANCELLED')            AS missed,
           count(*) FILTER (WHERE fp.attendance_status = 'NO_SHOW')          AS no_shows,
           count(*) FILTER (WHERE fp.attendance_status = 'WITHDRAWN')        AS withdrawals,
           count(*) FILTER (WHERE fp.session_status = 'CANCELLED')           AS cancellations,
           count(fp.student_id)                                              AS february_bookings
    FROM student AS st
    JOIN february_participation AS fp ON fp.student_id = st.student_id
    GROUP BY st.student_id, st.full_name
)
SELECT ac.full_name                    AS student,
       ac.missed,
       ac.no_shows,
       ac.withdrawals,
       ac.cancellations,
       ac.february_bookings,
       coalesce(fr.reschedules, 0)     AS reschedules_not_counted
FROM attendance_count AS ac
LEFT JOIN february_reschedule AS fr ON fr.student_id = ac.student_id
WHERE ac.missed >= 2
ORDER BY ac.missed DESC, student;

-- Q3 evidence: every February booking that was missed or rescheduled, for every student
EXPLAIN (ANALYZE, BUFFERS)
SELECT st.full_name                                                             AS student,
       to_char(ts.scheduled_start AT TIME ZONE 'Africa/Accra', 'YYYY-MM-DD HH24:MI') AS slot,
       su.subject_name                                                          AS subject,
       t.full_name                                                              AS tutor,
       CASE WHEN ts.status = 'CANCELLED' THEN 'CANCELLED' ELSE sp.attendance_status END AS outcome,
       ts.cancellation_party                                                    AS cancelled_by,
       true                                                                     AS counted_as_missed
FROM session_participant AS sp
JOIN tutoring_session AS ts ON ts.tutoring_session_id = sp.tutoring_session_id
JOIN student AS st          ON st.student_id = sp.student_id
JOIN subject AS su          ON su.subject_id = ts.subject_id
JOIN tutor AS t             ON t.tutor_id = ts.tutor_id
WHERE ts.scheduled_start >= TIMESTAMPTZ '2025-02-01 00:00 Africa/Accra'
  AND ts.scheduled_start <  TIMESTAMPTZ '2025-03-01 00:00 Africa/Accra'
  AND (sp.attendance_status IN ('NO_SHOW', 'WITHDRAWN') OR ts.status = 'CANCELLED')
UNION ALL
SELECT st.full_name,
       to_char(sr.previous_start AT TIME ZONE 'Africa/Accra', 'YYYY-MM-DD HH24:MI'),
       su.subject_name,
       t.full_name,
       'RESCHEDULED to ' || to_char(sr.new_start AT TIME ZONE 'Africa/Accra', 'YYYY-MM-DD HH24:MI'),
       NULL,
       false
FROM session_reschedule AS sr
JOIN tutoring_session AS ts    ON ts.tutoring_session_id = sr.tutoring_session_id
JOIN session_participant AS sp ON sp.tutoring_session_id = sr.tutoring_session_id
JOIN student AS st             ON st.student_id = sp.student_id
JOIN subject AS su             ON su.subject_id = ts.subject_id
JOIN tutor AS t                ON t.tutor_id = ts.tutor_id
WHERE ts.scheduled_start >= TIMESTAMPTZ '2025-02-01 00:00 Africa/Accra'
  AND ts.scheduled_start <  TIMESTAMPTZ '2025-03-01 00:00 Africa/Accra'
ORDER BY student, slot;

-- Q4 History of a disputed session: Abena Osei's Science session held on 19 February 2025
EXPLAIN (ANALYZE, BUFFERS)
WITH inputs AS (
    SELECT 'Abena Osei'::text   AS student_name,
           'Science'::text      AS subject_name,
           DATE '2025-02-19'    AS held_on
),
disputed_session AS (
    SELECT ts.tutoring_session_id,
           ts.scheduled_start,
           ts.duration_minutes,
           ts.status,
           sp.student_id,
           sp.attendance_status,
           sp.applied_hourly_rate_ghs
    FROM inputs AS i
    JOIN student AS st              ON st.full_name = i.student_name
    JOIN session_participant AS sp  ON sp.student_id = st.student_id
    JOIN tutoring_session AS ts     ON ts.tutoring_session_id = sp.tutoring_session_id
    JOIN subject AS su              ON su.subject_id = ts.subject_id
    WHERE su.subject_name = i.subject_name
      AND ts.status = 'HELD'
      AND ts.scheduled_start >= i.held_on::timestamp AT TIME ZONE 'Africa/Accra'
      AND ts.scheduled_start <  (i.held_on + 1)::timestamp AT TIME ZONE 'Africa/Accra'
),
history AS (
    SELECT 0                                                            AS step,
           'Originally booked'                                          AS event,
           NULL::timestamptz                                            AS moved_from,
           coalesce(sr.previous_start, ds.scheduled_start)              AS slot_start,
           coalesce(sr.previous_duration_minutes, ds.duration_minutes)  AS duration_minutes,
           NULL::text                                                   AS requested_by,
           NULL::text                                                   AS reason,
           NULL::text                                                   AS recorded_by,
           NULL::text                                                   AS session_status,
           NULL::numeric                                                AS billed_rate_ghs,
           NULL::numeric                                                AS charge_ghs,
           ds.student_id
    FROM disputed_session AS ds
    LEFT JOIN session_reschedule AS sr
           ON sr.tutoring_session_id = ds.tutoring_session_id
          AND sr.sequence_no = 1
    UNION ALL
    SELECT sr.sequence_no,
           'Rescheduled',
           sr.previous_start,
           sr.new_start,
           sr.new_duration_minutes,
           CASE WHEN sr.requested_by_party = 'UNKNOWN' THEN 'not recorded' ELSE sr.requested_by_party END,
           coalesce(sr.reason, 'not recorded'),
           CASE WHEN su.role = 'SYSTEM' THEN 'not recorded (legacy import)' ELSE su.full_name END,
           NULL,
           NULL,
           NULL,
           ds.student_id
    FROM disputed_session AS ds
    JOIN session_reschedule AS sr ON sr.tutoring_session_id = ds.tutoring_session_id
    JOIN staff_user AS su         ON su.staff_user_id = sr.rescheduled_by
    UNION ALL
    SELECT (SELECT count(*) FROM session_reschedule AS sr
            WHERE sr.tutoring_session_id = ds.tutoring_session_id) + 1,
           'Took place',
           NULL,
           ds.scheduled_start,
           ds.duration_minutes,
           NULL,
           NULL,
           NULL,
           ds.status || ' / ' || ds.attendance_status,
           ds.applied_hourly_rate_ghs,
           round(ds.applied_hourly_rate_ghs * ds.duration_minutes / 60.0, 2),
           ds.student_id
    FROM disputed_session AS ds
)
SELECT h.step,
       h.event,
       to_char(h.moved_from AT TIME ZONE 'Africa/Accra', 'YYYY-MM-DD HH24:MI') AS moved_from,
       to_char(h.slot_start AT TIME ZONE 'Africa/Accra', 'YYYY-MM-DD HH24:MI') AS slot,
       h.duration_minutes,
       h.requested_by,
       h.reason,
       h.recorded_by,
       rif.hourly_rate_ghs                                                     AS rate_in_force_ghs,
       rif.effective_from                                                      AS rate_effective_from,
       h.session_status,
       h.billed_rate_ghs,
       h.charge_ghs
FROM history AS h
LEFT JOIN LATERAL (SELECT r.hourly_rate_ghs, r.effective_from
                   FROM student_rate AS r
                   WHERE r.student_id = h.student_id
                     AND r.effective_from <= (h.slot_start AT TIME ZONE 'Africa/Accra')::date
                   ORDER BY r.effective_from DESC
                   LIMIT 1) AS rif ON true
ORDER BY h.step;

-- Q5 A student's hourly rate on a given date: Kojo Mensah on 10 February 2025
EXPLAIN (ANALYZE, BUFFERS)
WITH inputs AS (
    SELECT 'Kojo Mensah'::text  AS student_name,
           DATE '2025-02-10'    AS on_date
),
rate_period AS (
    SELECT st.full_name,
           r.effective_from,
           r.hourly_rate_ghs,
           r.change_reason,
           lead(r.effective_from)  OVER (PARTITION BY r.student_id ORDER BY r.effective_from) AS next_change_from,
           lead(r.hourly_rate_ghs) OVER (PARTITION BY r.student_id ORDER BY r.effective_from) AS next_rate_ghs
    FROM inputs AS i
    JOIN student AS st      ON st.full_name = i.student_name
    JOIN student_rate AS r  ON r.student_id = st.student_id
)
SELECT rp.full_name          AS student,
       i.on_date,
       rp.hourly_rate_ghs,
       rp.effective_from     AS in_force_from,
       rp.change_reason,
       rp.next_change_from,
       rp.next_rate_ghs
FROM rate_period AS rp
CROSS JOIN inputs AS i
WHERE rp.effective_from <= i.on_date
  AND (rp.next_change_from IS NULL OR rp.next_change_from > i.on_date);

-- D1 StudentDao.findById
EXPLAIN (ANALYZE, BUFFERS)
SELECT student_id, full_name, is_active
FROM brightpath.student
WHERE student_id = 4;

-- D2 StudentDao.findAll
EXPLAIN (ANALYZE, BUFFERS)
SELECT student_id, full_name, is_active
FROM brightpath.student
ORDER BY student_id;

-- D3 TutorDao.findById
EXPLAIN (ANALYZE, BUFFERS)
SELECT tutor_id, full_name, staff_user_id, is_active
FROM brightpath.tutor
WHERE tutor_id = 1;

-- D4 TutorDao.findAll
EXPLAIN (ANALYZE, BUFFERS)
SELECT tutor_id, full_name, staff_user_id, is_active
FROM brightpath.tutor
ORDER BY tutor_id;

-- D5 StudentDao.delete reference check: sessions for a student
EXPLAIN (ANALYZE, BUFFERS)
SELECT 1
FROM brightpath.session_participant
WHERE student_id = 4
LIMIT 1;

-- D6 TutorDao.delete reference check: sessions for a tutor
EXPLAIN (ANALYZE, BUFFERS)
SELECT 1
FROM brightpath.tutoring_session
WHERE tutor_id = 1
LIMIT 1;

-- T1 Trigger: rate in force when a student is marked attended
EXPLAIN (ANALYZE, BUFFERS)
SELECT student_rate_id, hourly_rate_ghs
FROM brightpath.student_rate
WHERE student_id = 4
  AND effective_from <= DATE '2025-02-19'
ORDER BY effective_from DESC
LIMIT 1;

-- T2 Trigger: places taken in a session
EXPLAIN (ANALYZE, BUFFERS)
SELECT count(*)
FROM brightpath.session_participant
WHERE tutoring_session_id = 36
  AND student_id <> 4
  AND attendance_status <> 'WITHDRAWN';

-- T3 Double-booking check: a tutor's sessions overlapping a new slot
EXPLAIN (ANALYZE, BUFFERS)
SELECT tutoring_session_id
FROM brightpath.tutoring_session
WHERE tutor_id = 1
  AND status IN ('SCHEDULED', 'HELD')
  AND brightpath.session_slot(scheduled_start, duration_minutes)
      && brightpath.session_slot(TIMESTAMPTZ '2025-02-19 18:00 Africa/Accra', 60);

-- A1 Audit history of one student
EXPLAIN (ANALYZE, BUFFERS)
SELECT audit_log_id, action, changed_by, changed_at
FROM brightpath.audit_log
WHERE entity_name = 'student'
  AND entity_key = '{"student_id": 4}'
ORDER BY changed_at;
