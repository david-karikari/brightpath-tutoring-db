-- =====================================================================
-- Bright Path Tutoring Centre - existing-system investigation
-- The five business questions from BUSINESS_QUESTIONS.md, answered
-- against the raw CSV data in the scratch schema raw_brightpath.
--
-- Prerequisite: investigation/sql/load_raw_csv.sql has been run.
-- "Today" is 2025-02-28; "last month" is February 2025, taken as the
-- half-open period [2025-02-01 00:00, 2025-03-01 00:00) in local time
-- (Africa/Accra, UTC+0; the export stores no time zone).
--
-- These queries answer the questions from the data AS EXPORTED. They do
-- not correct suspicious rows; each answer shows the rows that affect it
-- so the uncertainty is visible (see docs/EXISTING_SYSTEM_ASSESSMENT.md).
--
-- Run from the repository root:
--   psql -h <host> -p <port> -U postgres -d postgres -X -v ON_ERROR_STOP=1 \
--        -f investigation/sql/business_questions.sql
-- =====================================================================

SET search_path = raw_brightpath;
\pset footer on
\pset null '(null)'

-- Rate lookup used by Q2, Q4 and Q5 (written inline in each query):
--   1. the new_rate of the student's latest logged change with
--      effective_from <= the date; otherwise
--   2. the old_rate of the student's earliest logged change with
--      effective_from >  the date; otherwise
--   3. the rate shown in sessions.csv. The export says that column is
--      the student's CURRENT rate; for students with no logged change it
--      is assumed to have applied all month (assumption A-2 in the report).

-- ---------------------------------------------------------------------
\echo '=== Q1 How many sessions did each tutor deliver last month? ==='
\echo '    Completed sessions per tutor in February 2025, including tutors with none.'
SELECT t.tutor,
       count(s.session_id)                                       AS completed_sessions,
       count(s.session_id) FILTER (WHERE ts.tutor IS NULL)       AS of_which_subject_not_in_tutors_csv,
       count(s.session_id) FILTER (WHERE EXISTS (
            SELECT 1 FROM v_sessions o
            WHERE o.tutor = s.tutor AND o.session_id <> s.session_id
              AND o.status = 'COMPLETED' AND o.scheduled_for = s.scheduled_for)) AS of_which_in_double_booked_slot
FROM tutors t
LEFT JOIN v_sessions s
       ON s.tutor = t.tutor
      AND s.status = 'COMPLETED'
      AND s.scheduled_for >= '2025-02-01' AND s.scheduled_for < '2025-03-01'
LEFT JOIN v_tutor_subjects ts ON ts.tutor = s.tutor AND ts.subject = s.subject
GROUP BY t.tutor
ORDER BY completed_sessions DESC, t.tutor;

-- ---------------------------------------------------------------------
\echo '=== Q2 Which subjects bring in the most revenue? ==='
\echo '    Revenue by subject, completed February 2025 sessions, at the rate in force on the session date.'
WITH completed AS (
    SELECT s.*, s.scheduled_for::date AS session_date
    FROM v_sessions s
    WHERE s.status = 'COMPLETED'
      AND s.scheduled_for >= '2025-02-01' AND s.scheduled_for < '2025-03-01'
), priced AS (
    SELECT c.*,
           COALESCE(
             (SELECT r.new_rate_ghs FROM v_rate_changes r
               WHERE r.student_name = c.student_name AND r.effective_from <= c.session_date
               ORDER BY r.effective_from DESC LIMIT 1),
             (SELECT r.old_rate_ghs FROM v_rate_changes r
               WHERE r.student_name = c.student_name AND r.effective_from >  c.session_date
               ORDER BY r.effective_from ASC LIMIT 1),
             c.hourly_rate_ghs)                                         AS rate_in_force,
           EXISTS (SELECT 1 FROM v_rate_changes r WHERE r.student_name = c.student_name) AS rate_from_log
    FROM completed c
)
SELECT p.subject,
       count(*)                                                         AS completed_sessions,
       sum(p.rate_in_force   * p.duration_min / 60.0)::numeric(10,2)    AS revenue_ghs,
       sum(p.hourly_rate_ghs * p.duration_min / 60.0)::numeric(10,2)    AS revenue_at_export_rate_ghs,
       (sum(p.hourly_rate_ghs * p.duration_min / 60.0)
        - sum(p.rate_in_force * p.duration_min / 60.0))::numeric(10,2)  AS export_overstates_by_ghs,
       count(*) FILTER (WHERE NOT p.rate_from_log)                      AS sessions_priced_from_export_only,
       count(*) FILTER (WHERE NOT EXISTS (SELECT 1 FROM v_tutor_subjects ts
                                          WHERE ts.tutor = p.tutor AND ts.subject = p.subject)) AS sessions_with_unlisted_tutor_subject,
       count(*) FILTER (WHERE EXISTS (SELECT 1 FROM v_sessions o
                                      WHERE o.tutor = p.tutor AND o.session_id <> p.session_id
                                        AND o.status = 'COMPLETED' AND o.scheduled_for = p.scheduled_for)) AS sessions_in_double_booked_slot
FROM priced p
GROUP BY p.subject
ORDER BY revenue_ghs DESC, p.subject;

\echo '=== Q2 total ==='
WITH priced AS (
    SELECT s.*,
           COALESCE(
             (SELECT r.new_rate_ghs FROM v_rate_changes r
               WHERE r.student_name = s.student_name AND r.effective_from <= s.scheduled_for::date
               ORDER BY r.effective_from DESC LIMIT 1),
             (SELECT r.old_rate_ghs FROM v_rate_changes r
               WHERE r.student_name = s.student_name AND r.effective_from >  s.scheduled_for::date
               ORDER BY r.effective_from ASC LIMIT 1),
             s.hourly_rate_ghs) AS rate_in_force
    FROM v_sessions s
    WHERE s.status = 'COMPLETED'
      AND s.scheduled_for >= '2025-02-01' AND s.scheduled_for < '2025-03-01'
)
SELECT count(*)                                                    AS completed_sessions,
       sum(rate_in_force   * duration_min / 60.0)::numeric(10,2)   AS revenue_ghs,
       sum(hourly_rate_ghs * duration_min / 60.0)::numeric(10,2)   AS revenue_at_export_rate_ghs
FROM priced;

\echo '=== Q2 detail: sessions whose price differs from the exported rate ==='
SELECT s.session_id, s.subject, s.student_name, s.scheduled_for::date AS session_date,
       s.hourly_rate_ghs AS rate_in_export,
       COALESCE(
         (SELECT r.new_rate_ghs FROM v_rate_changes r
           WHERE r.student_name = s.student_name AND r.effective_from <= s.scheduled_for::date
           ORDER BY r.effective_from DESC LIMIT 1),
         (SELECT r.old_rate_ghs FROM v_rate_changes r
           WHERE r.student_name = s.student_name AND r.effective_from >  s.scheduled_for::date
           ORDER BY r.effective_from ASC LIMIT 1),
         s.hourly_rate_ghs) AS rate_in_force
FROM v_sessions s
WHERE s.status = 'COMPLETED'
  AND s.scheduled_for >= '2025-02-01' AND s.scheduled_for < '2025-03-01'
  AND s.hourly_rate_ghs <> COALESCE(
         (SELECT r.new_rate_ghs FROM v_rate_changes r
           WHERE r.student_name = s.student_name AND r.effective_from <= s.scheduled_for::date
           ORDER BY r.effective_from DESC LIMIT 1),
         (SELECT r.old_rate_ghs FROM v_rate_changes r
           WHERE r.student_name = s.student_name AND r.effective_from >  s.scheduled_for::date
           ORDER BY r.effective_from ASC LIMIT 1),
         s.hourly_rate_ghs)
ORDER BY s.scheduled_for;

-- ---------------------------------------------------------------------
\echo '=== Q3 Which students are slipping on attendance? ==='
\echo '    Students with two or more February 2025 sessions that were CANCELLED or NO_SHOW.'
\echo '    RESCHEDULED rows are shown separately and NOT counted as missed.'
SELECT student_name,
       count(*) FILTER (WHERE status = 'CANCELLED')                 AS cancelled,
       count(*) FILTER (WHERE status = 'NO_SHOW')                   AS no_show,
       count(*) FILTER (WHERE status IN ('CANCELLED','NO_SHOW'))    AS missed_total,
       count(*) FILTER (WHERE status = 'RESCHEDULED')               AS rescheduled_not_counted,
       count(*) FILTER (WHERE status = 'COMPLETED')                 AS completed
FROM v_sessions
WHERE scheduled_for >= '2025-02-01' AND scheduled_for < '2025-03-01'
GROUP BY student_name
HAVING count(*) FILTER (WHERE status IN ('CANCELLED','NO_SHOW')) >= 2
ORDER BY missed_total DESC, student_name;

\echo '=== Q3 evidence: every February CANCELLED or NO_SHOW row ==='
SELECT session_id, student_name, tutor, subject, scheduled_for, status
FROM v_sessions
WHERE scheduled_for >= '2025-02-01' AND scheduled_for < '2025-03-01'
  AND status IN ('CANCELLED','NO_SHOW')
ORDER BY student_name, scheduled_for;

-- ---------------------------------------------------------------------
\echo '=== Q4 A session full history, for a disputed bill ==='
\echo '    Abena Osei, Science, finally took place on 2025-02-19: every reschedule and the rate charged.'
-- The export stores each booking attempt as a separate row; the only link
-- between them is rescheduled_from = the earlier row's scheduled_for
-- (same student, tutor and subject). The chain is walked backwards from
-- the completed session.
WITH RECURSIVE chain AS (
    SELECT s.session_id, s.student_name, s.tutor, s.subject, s.scheduled_for,
           s.status, s.rescheduled_from, s.hourly_rate_ghs, s.duration_min, 0 AS steps_back
    FROM v_sessions s
    WHERE s.student_name = 'Abena Osei' AND s.subject = 'Science'
      AND s.status = 'COMPLETED' AND s.scheduled_for::date = '2025-02-19'
    UNION ALL
    SELECT p.session_id, p.student_name, p.tutor, p.subject, p.scheduled_for,
           p.status, p.rescheduled_from, p.hourly_rate_ghs, p.duration_min, c.steps_back + 1
    FROM chain c
    JOIN v_sessions p
      ON p.student_name = c.student_name AND p.tutor = c.tutor AND p.subject = c.subject
     AND p.scheduled_for = c.rescheduled_from
), ordered AS (
    SELECT c.*,
           row_number() OVER (ORDER BY c.steps_back DESC) AS event_no,
           count(*)     OVER ()                           AS events
    FROM chain c
)
SELECT o.event_no,
       CASE WHEN o.event_no = 1      THEN 'original booking'
            WHEN o.event_no = o.events THEN 'final session (reschedule ' || (o.event_no - 1) || ')'
            ELSE 'reschedule ' || (o.event_no - 1) END                    AS event,
       o.session_id, o.tutor, o.scheduled_for, o.status,
       o.rescheduled_from                                                AS moved_from,
       COALESCE(
         (SELECT r.new_rate_ghs FROM v_rate_changes r
           WHERE r.student_name = o.student_name AND r.effective_from <= o.scheduled_for::date
           ORDER BY r.effective_from DESC LIMIT 1),
         (SELECT r.old_rate_ghs FROM v_rate_changes r
           WHERE r.student_name = o.student_name AND r.effective_from >  o.scheduled_for::date
           ORDER BY r.effective_from ASC LIMIT 1),
         o.hourly_rate_ghs)                                              AS rate_in_force_on_this_date,
       o.hourly_rate_ghs                                                 AS rate_shown_in_export
FROM ordered o
ORDER BY o.event_no;

\echo '=== Q4 summary: rate charged for the session that took place ==='
-- times_rescheduled is computed by walking the same chain as above.
WITH RECURSIVE chain AS (
    SELECT s.session_id, s.student_name, s.tutor, s.subject, s.scheduled_for, s.rescheduled_from
    FROM v_sessions s
    WHERE s.student_name = 'Abena Osei' AND s.subject = 'Science'
      AND s.status = 'COMPLETED' AND s.scheduled_for::date = '2025-02-19'
    UNION ALL
    SELECT p.session_id, p.student_name, p.tutor, p.subject, p.scheduled_for, p.rescheduled_from
    FROM chain c
    JOIN v_sessions p
      ON p.student_name = c.student_name AND p.tutor = c.tutor AND p.subject = c.subject
     AND p.scheduled_for = c.rescheduled_from
)
SELECT s.session_id,
       s.scheduled_for::date                                         AS session_date,
       (SELECT count(*) - 1 FROM chain)                              AS times_rescheduled,
       (SELECT min(scheduled_for) FROM chain)                        AS originally_booked_for,
       r.effective_from                                              AS rate_change_effective_from,
       r.old_rate_ghs, r.new_rate_ghs,
       CASE WHEN s.scheduled_for::date < r.effective_from THEN r.old_rate_ghs ELSE r.new_rate_ghs END AS rate_charged_ghs_per_hour,
       s.duration_min,
       (CASE WHEN s.scheduled_for::date < r.effective_from THEN r.old_rate_ghs ELSE r.new_rate_ghs END
        * s.duration_min / 60.0)::numeric(10,2)                      AS amount_charged_ghs
FROM v_sessions s
JOIN v_rate_changes r ON r.student_name = s.student_name
WHERE s.student_name = 'Abena Osei' AND s.subject = 'Science'
  AND s.status = 'COMPLETED' AND s.scheduled_for::date = '2025-02-19';

-- ---------------------------------------------------------------------
\echo '=== Q5 What was a student rate on a given date? Kojo Mensah on 2025-02-10 ==='
\echo '    Rate log entries for the student:'
SELECT student_name, old_rate_ghs, new_rate_ghs, effective_from, changed_by
FROM v_rate_changes
WHERE student_name = 'Kojo Mensah'
ORDER BY effective_from;

\echo '    Rate in force on 2025-02-10:'
SELECT 'Kojo Mensah'::text AS student_name,
       DATE '2025-02-10'   AS on_date,
       COALESCE(
         (SELECT r.new_rate_ghs FROM v_rate_changes r
           WHERE r.student_name = 'Kojo Mensah' AND r.effective_from <= DATE '2025-02-10'
           ORDER BY r.effective_from DESC LIMIT 1),
         (SELECT r.old_rate_ghs FROM v_rate_changes r
           WHERE r.student_name = 'Kojo Mensah' AND r.effective_from >  DATE '2025-02-10'
           ORDER BY r.effective_from ASC LIMIT 1),
         (SELECT DISTINCT s.hourly_rate_ghs FROM v_sessions s WHERE s.student_name = 'Kojo Mensah')
       )                   AS hourly_rate_ghs,
       CASE
         WHEN EXISTS (SELECT 1 FROM v_rate_changes r WHERE r.student_name = 'Kojo Mensah' AND r.effective_from <= DATE '2025-02-10')
           THEN 'new_rate of the latest change effective on or before the date'
         WHEN EXISTS (SELECT 1 FROM v_rate_changes r WHERE r.student_name = 'Kojo Mensah' AND r.effective_from > DATE '2025-02-10')
           THEN 'old_rate of the first change effective after the date'
         ELSE 'no logged change: rate shown in sessions.csv (current rate)'
       END                 AS how_established,
       (SELECT DISTINCT s.hourly_rate_ghs FROM v_sessions s WHERE s.student_name = 'Kojo Mensah') AS rate_shown_in_sessions_csv;
