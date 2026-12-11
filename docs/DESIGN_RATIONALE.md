# Bright Path Tutoring Centre — Design Rationale

This document covers two deliverables:
- **the design rationale:** why the database is shaped the way it is;
- **the one improvement beyond the brief** (section 3).

The details live in the documents linked from each section. This page draws the main decisions together.

## 1. What the design had to fix

The three exports (`data/*.csv`) showed four problems. The [existing-system assessment](EXISTING_SYSTEM_ASSESSMENT.md) records each one with SQL evidence.

| Problem in the exports | Evidence | Design response |
|---|---|---|
| The same student and guardian details repeated on every session row, and a multi-valued subjects field | DQ-05, DQ-06 | Normalise to 3NF: `student`, `guardian`, `student_guardian`, `tutor_subject` ([MODEL.md §6.4](../MODEL.md)) |
| The rate column shows today's rate, so past bills cannot be reproduced | DQ-04 | Effective-dated `student_rate`, plus the rate billed recorded on each attended participation |
| Reschedules recorded as new rows with no link to the old ones | DQ-08 | One `tutoring_session`, with an insert-only `session_reschedule` chain |
| A tutor booked for two students in the same slot | DQ-02 | A database exclusion constraint |

## 2. Key decisions and why

1. **Rules are enforced by the database, not left to the application.**
   - **Double booking:** `tutoring_session_no_tutor_overlap` is a GiST `EXCLUDE` constraint on tutor and time range, for SCHEDULED and HELD sessions. Two overlapping bookings are refused even when they arrive at the same moment from different connections.
   - **Why not an application check:** the brief says this "cannot be left to the application to remember". A check-then-insert in Java has a race window; the constraint does not ([DDL_DESIGN §5](DDL_DESIGN.md)).
2. **A session is separate from each student's participation in it.**
   - **What it gives:** `tutoring_session` holds the tutor's slot and its status (SCHEDULED, HELD, CANCELLED). `session_participant` holds each student's outcome (BOOKED, ATTENDED, NO_SHOW, WITHDRAWN) and their billed rate.
   - **One-to-one:** a session with one participant.
   - **Groups:** need no new tables, only `max_participants` above 1. Capacity is checked under a row lock, so two receptionists cannot overfill a group ([MODEL.md §11](../MODEL.md), [DDL_DESIGN §7](DDL_DESIGN.md)).
   - **"Completed" (Q1):** a HELD session with at least one attended student, because a session can be held while every student is absent.
3. **Rates are history, and a bill never changes afterwards.**
   - **Rate changes:** a new row with `effective_from`. The rate in force on a date is the latest `effective_from` on or before it, and no two rates for a student can share a start date.
   - **Billing:** when a student is marked ATTENDED, a trigger stores the rate in force on the session's local date on the participation (`applied_student_rate_id`, `applied_hourly_rate_ghs`), and refuses any other rate.
   - **Result:** later rate corrections cannot silently change past revenue (Q2) or a disputed bill (Q4). Abena Osei's rescheduled session is billed GHS 60, the rate on the day it took place (AMB-04).
4. **Times are stored as moments; business dates in Accra time.**
   - Moments are `timestamptz`. "February" and "the rate on a date" are worked out in Africa/Accra local time (MODEL.md §6.8).
5. **Records with history are deactivated, never deleted.**
   - Students and tutors have `is_active`. Foreign keys are `ON DELETE RESTRICT`, so a student or tutor with sessions or rates cannot be deleted.
   - The Java DAOs turn that refusal into a `RecordInUseException` and offer `deactivate` instead ([JDBC_IMPLEMENTATION.md](JDBC_IMPLEMENTATION.md)).
   - The only cascade is on the `student_guardian` link rows.
6. **Legacy data is migrated honestly.**
   - The seed never edits the CSVs and never invents facts. Unknown actors are attributed to a `legacy.import` system user.
   - Tutor–subject pairs that appear only in sessions are loaded as `UNVERIFIED`.
   - The one double-booked export row is not migrated, and is kept in the staging schema for review ([SEED_DATA.md](SEED_DATA.md)).
   - Every assumption is in the ambiguity log, AMB-01 to AMB-30.
7. **Indexes only where a query pattern needs them.**
   - Each index has a stated purpose ([DDL_DESIGN §4.2](DDL_DESIGN.md)).
   - The one index added after measurement, `student_full_name_idx`, and the alternatives rejected are justified with `EXPLAIN ANALYZE` evidence ([PERFORMANCE_ANALYSIS.md](PERFORMANCE_ANALYSIS.md)).

### Progress-note storage (AMB-10)

**Recommendation:** keep progress notes in the relational table `progress_note`. Each note is attached to one participation by a composite foreign key to `session_participant`, and records `recorded_by` and `recorded_at`.

**Why the relational table:**
- **Integrity:** a note must belong to a student who was actually in that session (DR-19). Only a foreign key can guarantee that; a separate document store or file could not.
- **Size:** notes are short text, a few per session. That needs no separate store.
- **Accountability:** the legacy notes look copied. All 21 are one of four sentences, and some describe the wrong subject (DQ-09). The new table records who wrote each note and when, which the export never did. The legacy notes are loaded unchanged, attributed to `legacy.import`, so their doubtful origin stays visible.

**When to revisit:** if notes later grow into long reports or attachments, move the text to a document store and keep this table as the index of who wrote what, for which participation.

## 3. Improvement beyond the brief

### The improvement: history that cannot be skipped or erased

**What the brief asks for:** the brief asks that changes to rates and sessions record who made them and when.

**What this design adds:** the database itself guarantees that this history is complete and permanent, whatever program or person touches the data.

What was built (`sql/schema.sql`):
- **Every change is audited by the database, not the application.**
  - **What is captured:** row-level triggers on the eight business tables write an `audit_log` entry for every insert, update and delete, with before and after snapshots, the acting staff user and the time.
  - **The application cannot skip it:** no code path, including psql or another application, can avoid it.
- **An anonymous change is refused.** The triggers reject a change unless the session setting `brightpath.staff_user_id` names a staff user. The Java layer sets it inside every write transaction.
- **History cannot be rewritten:**
  - `audit_log` rejects UPDATE, DELETE and TRUNCATE;
  - `session_reschedule` is insert-only;
  - `student_rate` rows can never be deleted;
  - `tutoring_session` rows are cancelled, never deleted;
  - a session's time can only change through a new reschedule row.
- **Bills are checked when they are made.** The billed rate must be the one in force on the session's date, and attendance can only be recorded on a held session.

**Why it matters to the centre:**
- **Disputes:** a disputed bill, like Abena Osei's, can be answered from records nobody could have altered.
- **Cause of the old problems:** the old spreadsheets lost history exactly because anything could be overwritten.
- **Why the database:** a rule kept only in application code protects nothing against a direct edit.

**Evidence that it works:**
- **Rejection tests:** `sql/tests/validate_schema_rejections.sql` R17, R18, R25, R27, R40–R43 and R52–R55. They cover anonymous changes, deleting rates and reschedules, recording attendance before a session is held, billing the wrong rate, editing times directly, and editing, deleting or emptying the audit log. All 55 rejection tests are refused.
- **Final audit:** deletes on `audit_log`, `student_rate` and `tutoring_session` were each refused on the real database ([FINAL_PROJECT_AUDIT.md §4](FINAL_PROJECT_AUDIT.md)).
- **Java tests:** `StudentDaoIT` and `TutorDaoIT` show that deleting a record with history is refused. `StudentDaoIT` also checks that each student change is audited under the configured staff user.

**Its limits** ([DDL_DESIGN §11](DDL_DESIGN.md)):
- A PostgreSQL superuser can still disable triggers. Full protection needs an application login role without that power, which is not yet created.
- `tutor`, `subject`, `staff_user` and `progress_note` are not audited.
