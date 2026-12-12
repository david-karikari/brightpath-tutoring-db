# Bright Path Tutoring Centre — Seed Data and Legacy Migration

This document explains [`sql/seed.sql`](../sql/seed.sql). The script moves the centre's CSV exports into the production schema built by [`sql/schema.sql`](../sql/schema.sql) ([DDL_DESIGN.md](DDL_DESIGN.md)). It follows the approved migration rules in [`MODEL.md`](../MODEL.md) §6.6, §9 and §12, and the findings of [`EXISTING_SYSTEM_ASSESSMENT.md`](EXISTING_SYSTEM_ASSESSMENT.md) (DQ-xx references point there).

| Item | Value |
|---|---|
| Database / server | `brightpath_tutoring` on PostgreSQL 18.7 (localhost:5432) |
| Source | Schema `raw_brightpath`: the three CSV files staged unchanged (`sessions` 41 rows, `rate_changes` 2, `tutors` 4) |
| Target | Schema `brightpath` |
| Checks | [`sql/tests/validate_seed.sql`](../sql/tests/validate_seed.sql): 38 checks, all PASS |

## 1. How to run (psql)

Start psql in the project folder, connected to `brightpath_tutoring`, then:

1. **Load the source.** `\i investigation/sql/load_raw_csv.sql` loads the three CSV files into `raw_brightpath`.
2. **Create the schema.** `\i sql/schema.sql`, once.
3. **Run the seed.** `\i sql/seed.sql`. It ends with a table of row counts per table.
4. **Check the result.** `\i sql/tests/validate_seed.sql`. Every row should say PASS.

**Why it is safe to run:**
- **All or nothing.** The seed runs as one transaction: if any statement fails, nothing is written.
- **No duplicates on a second run.** Every row is inserted with a fixed id, for example `tutoring_session_id` = the CSV `session_id`. A second run fails on the first duplicate key, `staff_user_pkey`, and the transaction rolls back, so existing records are never duplicated or overwritten.
- **No hidden conflicts.** The seed has no `ON CONFLICT DO NOTHING`. A conflict always stops the seed rather than being skipped.
- **Plain SQL only.** The file contains only ordinary statements: no `DO` blocks, loops or functions.
- **Written for this export.** The seed assumes the data the investigation found: 41 / 2 / 4 rows, one guardian and one rate per student, and bookings moved at most twice. If the CSVs change, check those assumptions before running it again.

## 2. Source files used

| File (staged table) | Rows | Used for |
|---|---|---|
| `data/sessions.csv` (`raw_brightpath.sessions`) | 41 | tutors, subjects, students, guardians, sessions, reschedules, participants, notes, unverified qualifications, opening rates |
| `data/rate_changes.csv` (`raw_brightpath.rate_changes`) | 2 | opening rates of the two students with a logged change, and the changes themselves |
| `data/tutors.csv` (`raw_brightpath.tutors`) | 4 | tutors and confirmed qualifications |

The CSV files are unchanged (SHA-1 `9123425011ee…`, `0bffc1f29713…`, `7c3bbb70b117…`). The seed only reads `raw_brightpath`; it never changes it.

## 3. Mapping from CSV columns to production tables

### `sessions.csv`

| CSV column | Production | Notes |
|---|---|---|
| `session_id` | `tutoring_session.tutoring_session_id` | **Kept as the id**, so every session can be traced back to its source row. Rows 37 and 38 are not sessions (see `rescheduled_from`). |
| `student_name` | `student.full_name` → `session_participant.student_id` | One student per distinct name (7). |
| `guardian_name`, `guardian_phone`, `guardian_email` | `guardian` (+ `student_guardian`) | One guardian per distinct contact (7). The email is stored in lower case (§5). |
| `tutor` | `tutor.full_name` → `tutoring_session.tutor_id` | |
| `subject` | `subject.subject_name` → `tutoring_session.subject_id` | |
| `scheduled_for` | `tutoring_session.scheduled_start` | Read as Africa/Accra local time (the export has no time zone; MODEL.md §6.8). |
| `duration_min` | `tutoring_session.duration_minutes` | |
| `status` | `tutoring_session.status` + `session_participant.attendance_status` | See the table below. |
| `rescheduled_from` | `session_reschedule` | Links a row to the earlier row it replaced (§4, step 7). |
| `hourly_rate_ghs` | opening `student_rate` for students with no logged change | **Not used for billing.** The export shows each student's current rate, not the rate on the day (MODEL.md §6.6, DQ-04). |
| `progress_notes` | `progress_note.note_text` | Loaded word for word. |

| Export `status` | `tutoring_session.status` | `session_participant.attendance_status` |
|---|---|---|
| `COMPLETED` | `HELD` | `ATTENDED` (billed rate recorded) |
| `NO_SHOW` | `HELD` | `NO_SHOW` |
| `CANCELLED` | `CANCELLED`, party `UNKNOWN` | `BOOKED` |
| `RESCHEDULED` | — not a session: becomes a `session_reschedule` row of the session it belongs to | — |

### `rate_changes.csv`

| CSV column | Production |
|---|---|
| `student_name` | `student_rate.student_id` |
| `old_rate_ghs` | the student's opening `student_rate` row (effective 2025-02-01) |
| `new_rate_ghs`, `effective_from` | a `student_rate` row effective on that date |
| `changed_by` ("Centre manager") | `student_rate.authorized_by` → staff user `centre.manager` |

### `tutors.csv`

| CSV column | Production |
|---|---|
| `tutor` | `tutor.full_name` |
| `subjects` (e.g. "Maths; Science") | one `tutor_subject` row per subject, `CONFIRMED` |

## 4. Migration order

Each step relies only on steps before it, so every foreign key points at a row that already exists.

| Step | What | Rows |
|---|---|---|
| 0 | Typed copies of the source; the exclusion list; session plan (reschedule chains rebuilt, excluded rows removed) | — |
| 1 | `staff_user`: `legacy.import` (SYSTEM, id 1), `centre.manager` (MANAGER, id 2) | 2 |
| 2 | `tutor` (ids 1–4, alphabetical), `subject` (ids 1–4, alphabetical) | 4 + 4 |
| 3 | `tutor_subject`: 8 `CONFIRMED` from `tutors.csv`, 5 `UNVERIFIED` from sessions | 13 |
| 4 | `student` (ids 1–7 in order of first session), `guardian` (ids 1–7), `student_guardian` | 7 + 7 + 7 |
| 5 | `student_rate`: 7 opening rates and 2 logged changes | 9 |
| 6 | `tutoring_session` | 38 |
| 7 | `session_reschedule`: one statement for every first move, then one for every second move (each move must start where the previous one left the session, and the session only moves at the end of a statement). A guard (`every_reschedule_loaded`) then stops the seed if the export ever has a longer chain than that, instead of dropping a move. Then rescheduled sessions get their outcome | 2 |
| 8 | `session_participant`; the database records the billed rate for attended students | 38 |
| 9 | `progress_note` | 20 |
| 10 | Id counters moved past the migrated ids, so new rows get new ids | — |

The audit triggers record every change, attributed to `legacy.import`. That gives 155 audit entries: one per inserted row, plus 3 session updates (two reschedule moves and one final outcome). Before revision 5 it was 145, because the 2 staff users, 4 tutors and 4 subjects were not audited; before revision 3 it was 124: progress notes (20) and the `legacy_exclusion` row (1) were not yet audited.

### Production ids

| Tutor | id | | Subject | id | | Student (guardian) | student id = guardian id |
|---|---|---|---|---|---|---|---|
| Mr Adjei | 1 | | English | 1 | | Selorm Agbeko (Mr Agbeko) | 1 |
| Mr Tetteh | 2 | | French | 2 | | Esi Quaye (Mrs Quaye) | 2 |
| Ms Bonsu | 3 | | Maths | 3 | | Kojo Mensah (Mr Mensah) | 3 |
| Ms Owusu | 4 | | Science | 4 | | Abena Osei (Mrs Osei) | 4 |
| | | | | | | Maimuna Iddrisu (Mrs Iddrisu) | 5 |
| | | | | | | Adwoa Frimpong (Mrs Frimpong) | 6 |
| | | | | | | Fiifi Tetteh (Mr Tetteh) | 7 |

The ids are worked out from the source in a fixed order: alphabetically, or by first session id. They come out the same on every clean run.

## 5. Transformations and why

| Transformation | Why | Decided in |
|---|---|---|
| Export times read as Africa/Accra and stored as `timestamptz` | The export has no time zone; the centre is in Ghana (UTC+0) | MODEL.md §6.8, AMB-14 |
| Status split into session status and per-student attendance (table above) | Separates what happened to the slot from what happened to the student | §6.6, AMB-17 |
| Rows 36 → 37 → 38 become **one session (id 36)** with two reschedules: 1) 02-12 18:00 → 02-13 18:00, 2) 02-13 18:00 → 02-19 18:00 | One booking that was moved twice keeps one identity, the original booking's id | §9.2, AMB-20 |
| Opening rate per student, effective 2025-02-01, **assumed** (labelled in `change_reason`) | No start date exists in the source; every February session needs a rate | §9.1, AMB-03 |
| Opening rate value: `old_rate_ghs` for Kojo Mensah (60) and Abena Osei (50); the `sessions.csv` rate for the other five | The export's rate column is the current rate (assessment A-2) | §9.1 |
| Billed rate = the student's rate in force on the session's Accra date, recorded by the database when the student is marked attended | The export's rate column would bill sessions 3 and 9 at 70 instead of 60, and sessions 6, 12 and 14 at 60 instead of 50 | §6.6, AMB-04, AMB-24, DQ-04 |
| Guardian email stored in lower case; row 41's `TETTEH.G@example.com` merges with `tetteh.g@example.com` | Same name and phone; emails are case-insensitive | AMB-22, DQ-06 |
| Guardian "Mr Tetteh" and tutor "Mr Tetteh" kept as different people | A shared surname is not proof of identity | AMB-09 |
| Unknown actor and time of cancellations, reschedules, qualification confirmations and notes recorded as `legacy.import` at import time. Cancellation party and reschedule party are `UNKNOWN`; reasons are left empty | The export does not record them; nothing is invented | §6.6, AMB-13 |
| Each student's guardian is the primary contact; `relationship_to_student` is left empty | One guardian per student in the source; the relationship is not recorded | AMB-08 |
| `max_participants = 1` for every session | All legacy sessions are one-to-one | §6.6 |

Nothing else is changed. Names, phone numbers and note texts are stored exactly as recorded.

## 6. Excluded and quarantined records

Only **one** source record is not migrated. It stays unchanged in `raw_brightpath.sessions`.

| Source id | Record | Why it is excluded | Needed to migrate it |
|---|---|---|---|
| **session 40** | Kojo Mensah, Mr Adjei, Maths, 2025-02-25 13:00, 60 min, COMPLETED, export rate 70, note "Struggled with essay structure." | Same tutor and slot as session 39 (Adwoa Frimpong). The approved rule makes a double booking impossible: inserting it is **refused by the database** (`tutoring_session_no_tutor_overlap`, tested in a rolled-back transaction). Following AMB-02, session 39 is kept. | The manager must confirm which booking really took place (AMB-02, still awaiting confirmation). If it was 40, swap the exclusion in `seed.sql`. If both happened, the business must say how; for example, as a group session, which the model allows but the centre did not offer then. |

The exclusion is one row in the `seed_excluded` list in `seed.sql`, with its reason. Step 10 of the seed copies the excluded source row, unchanged and with that reason, into `brightpath.legacy_exclusion`, so the record and its progress note stay in the database for the manager's decision. They are not a session, so no report counts them.

**Effects of the exclusion** (from AMB-02):
- Mr Adjei has 13 delivered February sessions instead of 14.
- Kojo Mensah has one fewer attended session.
- Maths revenue is GHS 70 lower than if row 40 were billed.

The other suspicious records are **migrated, not excluded**, because the approved model has a safe place for each:

| Finding | How it is migrated | Source ids |
|---|---|---|
| 18 sessions with a tutor–subject pair missing from `tutors.csv` (DQ-03) | Migrated on `UNVERIFIED` qualifications: history is kept, but these pairs cannot be used for new bookings until the manager confirms them (AMB-01) | 2, 4, 5, 8, 12, 13, 14, 15, 16, 17, 19, 22, 23, 25, 26, 28, 29, 32 |
| Export rate differs from the rate in force (DQ-04) | Billed at the rate in force. The export value is not stored | 3, 6, 9, 12, 14 |
| Rescheduled bookings with no who, when or why (DQ-08) | Two reschedule rows on session 36, party `UNKNOWN`, actor `legacy.import` | 36, 37, 38 |
| Guardian email case variant (DQ-06) | Merged into one guardian, email in lower case | 41 (with 13, 18, 26) |
| Progress notes that look copied or don't fit the subject (DQ-09) | Loaded word for word; their reliability is recorded here, not corrected | e.g. 2, 4, 5, 17, 18, 20 |
| Cancellations with no party or reason (DQ-07) | `CANCELLED`, party `UNKNOWN` | 15, 34 |

## 7. Synthetic test fixtures

**None.** The seed contains only records taken from the CSV exports, plus the two staff users the approved model requires (the legacy-import actor and "Centre manager", who is the rate log's `changed_by`).

Group sessions, withdrawals and capacity are tested by [`sql/tests/validate_schema.sql`](../sql/tests/validate_schema.sql) and [`sql/tests/validate_schema_rejections.sql`](../sql/tests/validate_schema_rejections.sql) instead. Those files use clearly labelled test rows (ids 900001 and up) and roll them all back, so test rows never mix with business data.

## 8. Validation results

Every result below comes from running the scripts against `brightpath_tutoring`.

| Check | Result |
|---|---|
| Seed run (`\i sql/seed.sql`) | Completed. staff_user 2, tutor 4, subject 4, tutor_subject 13, student 7, guardian 7, student_guardian 7, student_rate 9, tutoring_session 38, session_reschedule 2, session_participant 38, progress_note 20, legacy_exclusion 1, audit_log 145 (revision 3; 124 before the notes audit) |
| Second run of the seed | Failed with `duplicate key value violates unique constraint "staff_user_pkey"` and rolled back. Counts unchanged (38 sessions, 124 audit rows) |
| Session 40 inserted on purpose (rolled back) | Rejected: `conflicting key value violates exclusion constraint "tutoring_session_no_tutor_overlap"` |
| `sql/tests/validate_seed.sql` | **40 of 40 PASS** (list below; checks 39 and 40 added in revision 3) |
| `sql/tests/validate_schema.sql` on the seeded data | **15 of 15** printed the expected value; all test rows rolled back |
| `sql/tests/validate_schema_rejections.sql` | **55 of 55** refused with the expected error; the seeded data was unchanged afterwards (38 sessions, 124 audit rows) |

`validate_seed.sql` checks:

- **Source:** the raw staging data is untouched (41 / 2 / 4).
- **Counts:** the row counts of every table match the plan.
- **Traceability:**
  - the source ids not migrated as sessions are exactly 37, 38 and 40;
  - 37 and 38 are the reschedules of session 36;
  - session 39 is HELD and session 40 is absent.
- **Fidelity:**
  - 0 sessions whose student, tutor, subject, time or duration differ from the source row;
  - 0 status or attendance values that break the mapping;
  - HELD / CANCELLED = 36 / 2; ATTENDED / NO_SHOW / BOOKED = 32 / 4 / 2;
  - the cancelled sessions are 15 and 34, with party UNKNOWN.
- **Qualifications:**
  - the CONFIRMED pairs match `tutors.csv` exactly;
  - the UNVERIFIED pairs are Adjei–English, Adjei–French, Tetteh–English, Tetteh–French and Bonsu–Science;
  - 18 sessions use them.
- **Guardians:** each student has exactly one primary guardian; Fiifi Tetteh's guardian is one record, `tetteh.g@example.com`.
- **Rates:**
  - 7 opening rates and 2 logged changes, which match `rate_changes.csv` and are authorized by the centre manager;
  - 0 attended sessions billed at anything other than the rate in force on the Accra date;
  - sessions billed differently from the export's rate column are exactly 3, 6, 9, 12 and 14;
  - 0 billed rates on non-attended students.
- **Reschedules:** session 36 moved 02-12 18:00 → 02-13 18:00 → 02-19 18:00, is HELD, and was billed GHS 60 (AMB-04).
- **Notes:** 0 notes differ from the source text; the only source note not migrated is session 40's; 0 notes on students who did not attend.
- **Integrity:**
  - 0 overlapping live sessions for a tutor;
  - 0 constraints not validated;
  - 0 duplicate students or guardians;
  - every audit entry written by the seed's transaction is by `legacy.import` (check 36; later changes by other staff users are not counted), and all 38 sessions have an insert entry;
  - the id counters are ahead of the migrated ids;
  - session 40's source row is kept in `legacy_exclusion` (check 39);
  - every progress note has an audit entry (check 40). The migrated notes are excused only on a database seeded before revision 3, where they were loaded before the notes audit existed; any note added later must still have an entry.

## 9. Remaining data-quality limitations

- **Opening rate dates are assumed.** 2025-02-01 is an assumption (AMB-03). If a student's rate changed during February without being logged, their bills are wrong, and the data cannot show it.
- **Five opening rates come from the export's "current" rate.** For students with no logged change, we assume that rate applied for all of February (assessment A-2).
- **Session 39 versus 40 is unconfirmed.** Keeping 39 rests on its lower id, which is weak evidence: ids are not in booking order (DQ-12a).
- **Five qualifications are unverified.** They support 18 historical sessions. The manager must confirm or correct each pair (AMB-01). Until then those tutors cannot be booked for those subjects.
- **Legacy who/when is unknown.** Cancellations, reschedules, qualification confirmations and notes carry the import actor and import time, not the real ones. Reports should not read `cancelled_at` or `recorded_at` on legacy rows as the real event time. The legacy rows are the ones by `legacy.import`.
- **Note reliability is unknown.** All 20 notes are one of four sentences, and several don't fit the session's subject (DQ-09). They are evidence of what was written, not of what was taught.
- **No guardian relationship.** The relationship to the student is not recorded for anyone.
- **Ms Owusu has no sessions.** Her two CONFIRMED subjects come only from `tutors.csv` (AMB-28).

## 10. Unresolved migration decisions

Each item below is adopted and implemented as MODEL.md proposes, and awaits the centre manager's confirmation (terms: MODEL.md §17.1). If the answer changes, the seed changes as shown:

| Decision | Current seed behaviour | Change if the answer differs |
|---|---|---|
| AMB-02: which of sessions 39 and 40 happened | 39 kept, 40 excluded | Edit the `seed_excluded` row |
| AMB-03: opening rate date | 2025-02-01 | One date in step 5 |
| AMB-04: rate for a rescheduled session | Rate on the day it took place (session 36: GHS 60) | Billing rule in the schema trigger; needs review |
| AMB-01 / AMB-28: which unverified pairs are real; whether `tutors.csv` counts as confirmed | 8 CONFIRMED, 5 UNVERIFIED | Data only: update `qualification_status` after the manager's review |
| AMB-07: cancellation responsibility | Party `UNKNOWN` | Update the two sessions once known |
| AMB-10: notes kept as written | Loaded unchanged | — |
| AMB-13: legacy actor | `legacy.import` (SYSTEM) | — |
