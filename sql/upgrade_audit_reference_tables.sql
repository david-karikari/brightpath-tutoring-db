-- Bright Path Tutoring Centre - audit staff user, tutor and subject changes
-- Run from the project folder: psql -h localhost -U postgres -d brightpath_tutoring -f sql/upgrade_audit_reference_tables.sql
-- Adds the standard audit trigger to the three tables that had none. Changes no rows; existing
-- rows have no INSERT entry, only changes from now on are recorded. Safe to run more than once.

BEGIN;

CREATE OR REPLACE TRIGGER staff_user_audit AFTER INSERT OR UPDATE OR DELETE ON brightpath.staff_user
    FOR EACH ROW EXECUTE FUNCTION brightpath.audit_row_change('staff_user_id');
CREATE OR REPLACE TRIGGER tutor_audit      AFTER INSERT OR UPDATE OR DELETE ON brightpath.tutor
    FOR EACH ROW EXECUTE FUNCTION brightpath.audit_row_change('tutor_id');
CREATE OR REPLACE TRIGGER subject_audit    AFTER INSERT OR UPDATE OR DELETE ON brightpath.subject
    FOR EACH ROW EXECUTE FUNCTION brightpath.audit_row_change('subject_id');

COMMIT;
