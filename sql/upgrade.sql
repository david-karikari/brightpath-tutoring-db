-- Bright Path Tutoring Centre - bring any existing database up to the current schema
-- Run from the project folder: psql -h localhost -U postgres -d brightpath_tutoring -v ON_ERROR_STOP=1 -f sql/upgrade.sql
-- Runs every upgrade script in the order it was written. Each one is safe to run more than once and
-- changes no business rows, so this file can be run on a database of any age, including a new build,
-- where it changes nothing. With ON_ERROR_STOP it stops at the first problem. The last step checks
-- that every object the upgrades add is present.

\ir performance_indexes.sql
\ir upgrade_reporting_and_audit.sql
\ir upgrade_nonblank_names.sql
\ir upgrade_legacy_import_guard.sql
\ir upgrade_student_no_overlap.sql
\ir upgrade_audit_reference_tables.sql
\ir upgrade_nonblank_reference_names.sql
\ir upgrade_active_bookings.sql

-- Objects every upgrade adds
-- Expected: 'Upgrade complete: 23 of 23 objects present'
BEGIN;

CREATE TEMP TABLE upgrade_check (
    object_name text PRIMARY KEY,
    present     boolean NOT NULL,
    CONSTRAINT upgrade_object_present CHECK (present)
) ON COMMIT DROP;

INSERT INTO upgrade_check (object_name, present)
SELECT o.object_name,
       EXISTS (SELECT 1 FROM pg_class WHERE relnamespace = 'brightpath'::regnamespace AND relname = o.object_name)
    OR EXISTS (SELECT 1 FROM pg_constraint WHERE connamespace = 'brightpath'::regnamespace AND conname = o.object_name)
    OR EXISTS (SELECT 1 FROM pg_trigger AS t JOIN pg_class AS c ON c.oid = t.tgrelid
               WHERE c.relnamespace = 'brightpath'::regnamespace AND NOT t.tgisinternal AND t.tgname = o.object_name)
FROM (VALUES ('student_full_name_idx'), ('legacy_exclusion'), ('legacy_exclusion_audit'), ('progress_note_audit'),
             ('monthly_tutor_summary'), ('student_full_name_not_blank'), ('tutor_full_name_not_blank'),
             ('session_participant_no_overlap'), ('tutoring_session_no_student_overlap'),
             ('staff_user_audit'), ('tutor_audit'), ('subject_audit'),
             ('guardian_full_name_not_blank'), ('subject_name_not_blank'),
             ('staff_user_username_not_blank'), ('staff_user_full_name_not_blank'),
             ('tutoring_session_no_tutor_overlap'), ('student_audit'), ('tutoring_session_audit'),
             ('session_participant_audit'), ('student_rate_audit'),
             ('session_participant_active_student'), ('tutoring_session_active_tutor')) AS o(object_name);

SELECT 'Upgrade complete: ' || count(*) FILTER (WHERE present) || ' of ' || count(*) || ' objects present' AS result
FROM upgrade_check;

COMMIT;

-- The legacy-import guard is a function body, so it is checked by behaviour:
-- sql/tests/validate_schema_rejections.sql R59 must still be refused.
