-- Bright Path Tutoring Centre - refuse blank guardian, subject and staff user names in an existing database
-- Run from the project folder: psql -h localhost -U postgres -d brightpath_tutoring -f sql/upgrade_nonblank_reference_names.sql
-- Changes no rows. If a stored name is blank, adding the constraint fails and nothing is changed:
-- the first query lists any such rows so they can be corrected by hand first. Safe to run more than once.

-- Names that would break the new rule
-- Expected: no rows
SELECT 'guardian' AS table_name, guardian_id AS id, full_name AS name
FROM brightpath.guardian
WHERE btrim(full_name, E' \t\r\n') = ''
UNION ALL
SELECT 'subject', subject_id, subject_name
FROM brightpath.subject
WHERE btrim(subject_name, E' \t\r\n') = ''
UNION ALL
SELECT 'staff_user', staff_user_id, username || ' / ' || full_name
FROM brightpath.staff_user
WHERE btrim(username, E' \t\r\n') = '' OR btrim(full_name, E' \t\r\n') = '';

BEGIN;

ALTER TABLE brightpath.guardian
    DROP CONSTRAINT IF EXISTS guardian_full_name_not_blank,
    ADD CONSTRAINT guardian_full_name_not_blank CHECK (btrim(full_name, E' \t\r\n') <> '');

ALTER TABLE brightpath.subject
    DROP CONSTRAINT IF EXISTS subject_name_not_blank,
    ADD CONSTRAINT subject_name_not_blank CHECK (btrim(subject_name, E' \t\r\n') <> '');

ALTER TABLE brightpath.staff_user
    DROP CONSTRAINT IF EXISTS staff_user_username_not_blank,
    ADD CONSTRAINT staff_user_username_not_blank CHECK (btrim(username, E' \t\r\n') <> ''),
    DROP CONSTRAINT IF EXISTS staff_user_full_name_not_blank,
    ADD CONSTRAINT staff_user_full_name_not_blank CHECK (btrim(full_name, E' \t\r\n') <> '');

COMMIT;
