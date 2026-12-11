-- Bright Path Tutoring Centre - performance changes for an existing database
-- Run from the project folder: psql -h localhost -U postgres -d brightpath_tutoring -f sql/performance_indexes.sql
-- Adds no constraints and changes no rows. Safe to run more than once.

-- Student lookups by name (business questions Q4 and Q5, and finding a student at the front desk)
CREATE INDEX CONCURRENTLY IF NOT EXISTS student_full_name_idx ON brightpath.student (full_name);

-- Planner statistics: the tables are too small for autovacuum to analyse them on its own
ANALYZE brightpath.staff_user, brightpath.tutor, brightpath.subject, brightpath.tutor_subject,
        brightpath.student, brightpath.guardian, brightpath.student_guardian, brightpath.student_rate,
        brightpath.tutoring_session, brightpath.session_reschedule, brightpath.session_participant,
        brightpath.progress_note, brightpath.audit_log;
