-- Bright Path Tutoring Centre - refuse blank student and tutor names in an existing database
-- Run from the project folder: psql -h localhost -U postgres -d brightpath_tutoring -f sql/upgrade_nonblank_names.sql
-- Changes no rows. If a stored name is blank, adding the constraint fails and nothing is changed:
-- the first query lists any such rows so they can be corrected by hand first. Safe to run more than once.

-- Names that would break the new rule
-- Expected: no rows
SELECT 'student' AS table_name, student_id AS id, full_name
FROM brightpath.student
WHERE btrim(full_name, E' \t\r\n') = ''
UNION ALL
SELECT 'tutor', tutor_id, full_name
FROM brightpath.tutor
WHERE btrim(full_name, E' \t\r\n') = '';

BEGIN;

ALTER TABLE brightpath.student
    DROP CONSTRAINT IF EXISTS student_full_name_not_blank,
    ADD CONSTRAINT student_full_name_not_blank CHECK (btrim(full_name, E' \t\r\n') <> '');

ALTER TABLE brightpath.tutor
    DROP CONSTRAINT IF EXISTS tutor_full_name_not_blank,
    ADD CONSTRAINT tutor_full_name_not_blank CHECK (btrim(full_name, E' \t\r\n') <> '');

COMMIT;
