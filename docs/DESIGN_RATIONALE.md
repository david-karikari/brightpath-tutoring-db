# Bright Path Tutoring Centre — Design Rationale

This document covers two deliverables:
- **the design rationale:** why the database is shaped the way it is, how it was normalised (section 3), where progress notes are stored (section 4) and what the design trades away (section 5);
- **the one improvement beyond the brief** (section 6).

The details live in the documents linked from each section. This page draws the main decisions together.

## 1. What the design had to fix

The three exports (`data/*.csv`) showed four problems. The [existing-system assessment](EXISTING_SYSTEM_ASSESSMENT.md) records each one with SQL evidence.

| Problem in the exports | Evidence | Design response |
|---|---|---|
| The same student and guardian details repeated on every session row, and a multi-valued subjects field | DQ-05, DQ-06 | Normalise to BCNF: `student`, `guardian`, `student_guardian`, `tutor_subject` (§3) |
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
   - The one double-booked export row is not migrated as a session. Its source row is kept unchanged in `legacy_exclusion`, with the reason, so the manager can decide on it ([SEED_DATA.md](SEED_DATA.md)).
   - Every assumption is in the ambiguity log, AMB-01 to AMB-30.
7. **Indexes only where a query pattern needs them.**
   - Each index has a stated purpose ([DDL_DESIGN §4.2](DDL_DESIGN.md)).
   - The one index added after measurement, `student_full_name_idx`, and the alternatives rejected are justified with `EXPLAIN ANALYZE` evidence ([PERFORMANCE_ANALYSIS.md](PERFORMANCE_ANALYSIS.md)).

8. **History is complete and permanent, whoever changes the data.** The brief implies that the centre must know who changed rates, sessions and notes, and when. The database guarantees it:
   - **Audit:** row-level triggers on every table except `audit_log` itself (thirteen) write an `audit_log` entry for every insert, update and delete, with before and after snapshots, the acting staff user and the time. No program, including psql, can skip writing the entry.
   - **No anonymous changes:** the triggers refuse a change unless `brightpath.staff_user_id` names a staff user. The Java layer sets it in every write transaction.
   - **History cannot be rewritten:** `audit_log` refuses UPDATE, DELETE and TRUNCATE; `session_reschedule` is insert-only; rates are never deleted; sessions are cancelled, never deleted; a session's time changes only through a reschedule row.
   - **Evidence:** rejection tests R17, R18, R25, R27, R40–R43 and R52–R55 in `sql/tests/validate_schema_rejections.sql`; A18 in `sql/tests/validate_schema.sql` for tutor, subject and staff user changes.
   - **Limits** ([DDL_DESIGN §11](DDL_DESIGN.md)): a PostgreSQL superuser can disable triggers, and the acting staff user is whatever the client sets in `brightpath.staff_user_id`. The entry cannot be skipped, but a client could name the wrong staff user; tying staff users to database login roles would prevent that.

## 3. Normalisation

The design was normalised from the export, not asserted. Names below are the export's columns.

### 3.1 The export as one relation

`tutors.csv` holds `tutor, subjects`, where `subjects` is a list such as "Maths; Science". `rate_changes.csv` holds `student_name, old_rate_ghs, new_rate_ghs, effective_from, changed_by`. `sessions.csv` holds one row per booking:

`S(session_id, student_name, guardian_name, guardian_phone, guardian_email, tutor, subject, scheduled_for, duration_min, status, rescheduled_from, hourly_rate_ghs, progress_notes)`

Functional dependencies found in the data (the evidence is in the [existing-system assessment](EXISTING_SYSTEM_ASSESSMENT.md)):

| # | Dependency | Meaning |
|---|---|---|
| FD1 | `session_id` → every other column | The export's key |
| FD2 | `student_name` → `guardian_name` | Each student has one listed guardian in the export (DQ-05). **Deliberately not kept** (see 3NF below). |
| FD3 | `guardian_name` → `guardian_phone, guardian_email` | Contact details belong to the guardian, repeated on every row (DQ-05, DQ-06) |
| FD4 | `student_name` → `hourly_rate_ghs` | The export shows the student's *current* rate on every row (DQ-04) |
| FD5 | `student_name, effective date` → rate | The rate log: the real dependency of a rate (`rate_changes.csv`) |
| FD6 | `tutor` →→ `subject` | A tutor teaches a set of subjects (a multi-valued dependency) |

### 3.2 Step by step

- **1NF.** `tutors.csv`'s `subjects` is a list, so it is not atomic. Splitting it gives one row per pair: `tutor_subject(tutor, subject)`, which also turns FD6 into an ordinary table. Every other column is already single-valued.
- **2NF.** A partial dependency needs a composite key, so only two of the export's relations can have one:
  - `S` is keyed by the single column `session_id` (FD1), so it is already in 2NF.
  - `tutor_subject(tutor, subject)` has no non-key column, so nothing can depend on part of its key.
  - `rate_changes(student_name, effective_from, …)`: `new_rate_ghs` and `changed_by` depend on the whole key. `old_rate_ghs` is not a partial dependency; it repeats the `new_rate_ghs` of the student's previous row. It is redundancy between rows, so it is not stored: `student_rate` keeps one row per rate, and the previous rate is the row before.

  **The split of a session into `tutoring_session` and `session_participant` is not a 2NF step.** It is a modelling decision (R5, AMB-15): a session may hold several students, so attendance and the billed rate belong to the student's place in the session. The new table's key is (session, student), and its columns depend on that whole key.
- **3NF.** FD2 and FD3 are transitive (session → student → guardian → contact details), and FD4 is transitive (session → student → rate). Removing them gives:
  - `student` and `guardian`, linked by `student_guardian`. **FD2 is deliberately not kept.** It holds in the export only because the export has one guardian column. The business has students with two guardians (AMB-08), so the link is M:N, and guardian is no longer functionally determined by student. Which guardian is the main contact is a flag on the link (`is_primary_contact`), at most one per student.
  - `student_rate(student_id, effective_from, hourly_rate_ghs)`, which follows FD5. FD4 is dropped: it was only ever true for "today", which is the reason past bills could not be reproduced.
  - `rescheduled_from` repeats an earlier row's time. It becomes `session_reschedule`, keyed by (session, sequence_no).
  - `progress_notes` depends on (session, student) and becomes `progress_note`, linked to the participation.
- **BCNF.** In every table, each determinant is a candidate key:
  - `student_rate` has two candidate keys, `student_rate_id` and (`student_id`, `effective_from`). Both are declared (the primary key and `student_rate_one_per_day`).
  - `guardian`: a non-null email also determines the guardian, and it is declared unique (`guardian_email_unique`).
  - `tutor_subject` and `session_participant` have their natural keys as primary keys: (tutor, subject) and (session, student).
  - `session_reschedule` has a surrogate primary key, and its natural key (session, `sequence_no`) is declared unique. Both are candidate keys, and every other column depends on either.
  - The no-overlap rule for a tutor's active sessions is an exclusion constraint over time ranges, not a functional dependency, so it does not affect the normal form.

### 3.3 Two deliberate copies, and why they are not anomalies

- **`session_participant.applied_hourly_rate_ghs`** looks determined by `applied_student_rate_id`. It is not a dependency the design must keep. It is the amount **billed at that moment**, and it must stay fixed if the rate row is later corrected (test A10). It is a historical fact, protected by a trigger, not a derived value.
- **`session_reschedule.previous_start`** repeats the earlier step's `new_start`. Each reschedule is an insert-only record of what staff saw at the time, so a later correction cannot rewrite it. A trigger keeps the chain consistent.

## 4. Progress-note storage (AMB-10)

### 4.1 What the notes need

From the export (DQ-09) and the business:
- **Shape:** short free text, one per attended student per session. 21 in the export, all one of four sentences; no attachments.
- **Integrity:** a note must belong to a student who actually attended that session. (Some legacy notes describe the wrong subject; that needs the tutor to correct it, and the audit records the correction.)
- **Questions asked of notes:** "notes for this student over time", "notes for this session", and who wrote each one. These are always read alongside sessions and students.
- **Accountability:** who wrote or changed a note, and when.

### 4.2 Options compared

| Need | Relational table `progress_note` | JSONB column on `session_participant` | Separate document database |
|---|---|---|---|
| Note belongs to an attended participation | **Foreign key plus trigger** | Implicit (stored on the row), but several notes per participation means an array, with no per-note keys | Not enforceable; the application must check across two systems |
| Notes per student over time | Join on indexed keys | Unnest JSON on every read | A second query, joined in the application |
| Who wrote it, when, and changes | Columns plus the audit trigger | Inside the JSON; every edit rewrites the whole array and audits it as one change | A separate audit mechanism |
| Varying structure | Not needed: notes are plain text | Fits varying structure, which the notes do not have | Fits large or varied documents |
| Operations | One database, one backup, one access model | Same as relational | A second system to run, secure, back up and keep in step |
| Text search | `ILIKE` now; a full-text index later | Possible but awkward | Strong |

### 4.3 Decision

**The relational table.** The deciding needs are integrity (a note must belong to an attended participation) and accountability. Only the table gives both with a declared key, a trigger and the same audit as all other history, at no operational cost.

**What it costs:**
- Rich formatting or attachments would not fit well.
- Search beyond simple matching needs a full-text index, which is not built yet.

**When to revisit:** if notes grow into long reports or attachments, move the text to a document store and keep `progress_note` as the index of who wrote what, for which participation.

**Legacy notes:** the 21 legacy notes look copied. They are loaded unchanged and attributed to the legacy import, not cleaned or invented. Session 40's note stays in its `legacy_exclusion` source row.

## 5. Trade-offs

| Choice | Gained | Given up |
|---|---|---|
| Rules in the database (constraints, triggers) | Enforced for every program and under concurrency | Logic in PL/pgSQL as well as Java; harder to change without a migration |
| Effective-dated rates plus the rate stored on each bill | Past bills reproducible and fixed | Two places hold a rate amount, deliberately (section 3.3) |
| Insert-only reschedules and audit | Disputes answered from records nobody could alter | Mistakes are corrected by new rows, not edits; the tables only grow |
| Cancel and deactivate, never delete | No lost history | Lists need `is_active` / status filters |
| Session 40 excluded, kept in `legacy_exclusion` | No double booking in the live data | Q1 and Q2 differ from the raw export (Adjei 13 not 14, Maths 340 not 410) until the manager decides |
| Accra local dates for business rules | "February" and "rate on a date" match the centre's calendar | Reports must convert, not use UTC dates |
| A student cannot be in two overlapping sessions (AMB-21, revision 5) | Group sessions cannot give a student an impossible timetable, whichever tutors are involved | A trigger check rather than a declarative constraint, because a participation row does not hold the session's time; it locks the student row to stay safe under concurrency ([DDL_DESIGN §16](DDL_DESIGN.md)) |

## 6. Improvement beyond the brief

### The improvement: a monthly management report per tutor

**The business problem:** the brief asks five one-off questions about February. Running the centre needs the same picture every month, for every tutor: how much teaching was delivered, how it went (attendance, no-shows, cancellations), what it brought in, and whether the month is complete. Today this means filtering spreadsheet rows by hand, and the export shows why that goes wrong: it counts a double-booked hour twice, and it prices every session at today's rate.

**What is beyond the brief:** Q1 and Q2 answer one month, one measure at a time. The view gives every month at once, in one row per tutor, and adds hours delivered, no-shows, cancellations and sessions whose outcome was never recorded, none of which the brief asks for.

**What was built:** the view `brightpath.monthly_tutor_summary` (`sql/schema.sql`; `sql/upgrade_reporting_and_audit.sql` adds it to an existing database). One row per tutor per month, including tutors with no sessions:

| Column | Meaning |
|---|---|
| `sessions_delivered`, `hours_delivered` | HELD sessions with at least one attended student: the same rule as Q1 |
| `students_attended`, `student_no_shows` | Attendance outcomes |
| `sessions_cancelled`, `sessions_still_scheduled` | Sessions that did not run, or whose outcome is not yet recorded |
| `revenue_ghs` | Each attended student charged the rate stored on the bill: the same rule as Q2 |

**Why it matters:**
- **One definition everywhere.** The monthly report and the business questions cannot drift apart, because the view uses the same rules as Q1 and Q2.
- **No rework each month.** `SELECT * FROM brightpath.monthly_tutor_summary WHERE month = DATE '2025-02-01'` replaces manual totals.
- **Spots gaps.** `sessions_still_scheduled` above zero for a past month means outcomes were never recorded, so the month should not be closed yet.
- **Cheap to run.** A view over existing tables: no stored copy to keep in step, nothing to maintain.

**Evidence:**
- February 2025 on `brightpath_tutoring`: Adjei 13 sessions, GHS 880; Tetteh 12, GHS 750; Bonsu 7, GHS 470; Owusu 0, GHS 0.
- **V6** in `sql/tests/validate_business_questions.sql`: 0 tutors where the view disagrees with Q1's rule.
- **V7:** the view's February revenue, 2,100.00, equals Q2's total, with one row per tutor (4).
- **V8:** the view's February hours (32.00), cancellations (2), still-scheduled sessions (0) and no-shows (4) equal the same counts taken straight from the sessions.
- **Used from Java:** `MonthlyTutorSummaryDao` reads the view through JDBC, and the demo prints February 2025 with the figures above. `MonthlyTutorSummaryDaoIT` checks it against its own sessions on the test database ([JDBC_IMPLEMENTATION.md](JDBC_IMPLEMENTATION.md)).
- V6–V8 each print PASS or FAIL. V6 uses a full join, so a tutor missing from the view, or a row with no tutor, also fails.

**Limits:**
- **It is not payroll or invoicing.** There is no tutor pay rate in the data, and families, not tutors, are billed. Revenue is credited to the tutor who taught the session, which is what a management report needs. Paying tutors would need a pay-rate table; invoicing families would need a per-guardian report over `session_participant`.
- Every tutor appears in every month, including inactive tutors, so a gap shows as zeros rather than a missing row.
- A month appears once any session falls in it.
