# Bright Path Tutoring Centre — Existing System Assessment

> **Purpose.** Establish an evidence-based baseline of today's CSV-based records before the approved model (`MODEL.md`) is implemented.
> **Scope.** The three supplied exports, loaded unchanged into a scratch PostgreSQL schema and investigated with SQL. No production schema, seed data or Java code was created. The CSV files were not modified.
> **Evidence.** Every result in this report is copied from executed query output. The complete output is in [`investigation/results/`](../investigation/results/); the queries are in [`investigation/sql/`](../investigation/sql/). Check IDs (DQ-xx) and question IDs (Q1–Q5) match the headings in those files.

---

## Contents

1. [Summary](#1-summary)
2. [Method and environment](#2-method-and-environment)
3. [The existing system](#3-the-existing-system)
4. [Data-quality findings](#4-data-quality-findings)
5. [Assessment by area](#5-assessment-by-area)
6. [Business questions Q1–Q5](#6-business-questions-q1q5)
7. [Performance assessment](#7-performance-assessment)
8. [Recommendations mapped to the approved design](#8-recommendations-mapped-to-the-approved-design)
9. [Assumptions and open points](#9-assumptions-and-open-points)
10. [Commands executed and outcomes](#10-commands-executed-and-outcomes)
11. [Files](#11-files)

---

## 1. Summary

Today the centre keeps its records as three flat exports: a 41-row session log that repeats student and guardian details on every row, a two-row log of rate changes, and a four-row list of tutors and the subjects they teach.

**What works.** The values are clean at the field level. Every value parses as its intended type, no required field is empty, status values use one consistent vocabulary, session IDs are unique, phone and email formats are valid, and the one rescheduling chain links up end to end. All five business questions can be answered from the data — but only by combining files, inferring links and applying rules that the files themselves do not state.

**What does not.** The structure lets inconsistent and impossible records in, and it loses history:

| # | Weakness | Evidence (executed) |
|---|---|---|
| W1 | **A tutor was double-booked, and both sessions were recorded as delivered and billed** | Mr Adjei, 2025-02-25 13:00, sessions 39 and 40 (DQ-02a, DQ-12d) |
| W2 | **Tutors delivered subjects their list does not include** | 18 of 41 sessions, 5 unlisted pairs; 15 of them Completed (DQ-03b/c) |
| W3 | **The session export shows the wrong historical rate** | 7 rows show a rate GHS 10 higher than the rate in force; February revenue at the exported rate is GHS 2,220 vs GHS 2,170 at the correct rates (DQ-04c, Q2) |
| W4 | **Rate history exists for only 2 of 7 students** | 20 of 33 completed February sessions can only be priced at the "current" rate (DQ-04a, Q2) |
| W5 | **Guardian details are copied onto every row** | 123 guardian values stored where 21 are needed; one email already differs in letter case (DQ-05b, DQ-06a) |
| W6 | **Progress notes are unreliable and unattributed** | 4 note texts reused 21 times across students and subjects; 7 notes do not fit the session's subject; no author or time (DQ-09b/c/e) |
| W7 | **A reschedule is a new row linked only by a date-time** | No who, when, why or requested-by; the link is inferred by matching times (DQ-08a/d) |
| W8 | **One status per row mixes session outcome and attendance** | No way to record a group session or one student's outcome within it (§5.11) |
| W9 | **No audit trail** | No column records who created or changed a session, note or contact detail (DQ-08d, DQ-09e) |

**Business questions (raw data, as exported):**

| Q | Answer from executed SQL | Reliability from the CSVs |
|---|---|---|
| Q1 | Mr Adjei **14**, Mr Tetteh **12**, Ms Bonsu **7**, Ms Owusu **0** | Counts are reproducible, but Adjei's 14 includes the double-booked pair; 15 of the 33 sessions are in unlisted tutor–subject pairs. |
| Q2 | English **GHS 700**, Science **620**, French **440**, Maths **410** (total **2,170**) | Correct only if the rate log is complete; 20 of 33 sessions are priced at a rate the export calls "current". English depends on 9 sessions in unlisted pairs. |
| Q3 | **Selorm Agbeko** — 2 cancelled + 2 no-show = **4** | Reliable for the rule as stated; the export cannot say who cancelled. Abena Osei's 2 reschedules are deliberately not counted. |
| Q4 | Booked 2025-02-12 18:00 → moved to 02-13 18:00 → moved to **02-19 18:00**, held; **2 reschedules**; rate **GHS 60/hour**, **GHS 60** charged | The chain is inferred by matching date-times; who moved it, when and why are not recorded. |
| Q5 | Kojo Mensah on 2025-02-10: **GHS 60/hour** | Comes from the `old_rate` of a change effective 2025-02-15; the session export shows 70 for every Kojo row. |

**Performance.** No benchmark evidence exists for the existing system, and none is invented here. The assessment of "performance" is about data quality and operational effort, not response times (§7).

**The approved design addresses every weakness** (§8) — most of them with constraints the database enforces, not with application discipline.

---

## 2. Method and environment

### 2.1 Environment

| Item | README specification | Used for this assessment | Why |
|---|---|---|---|
| PostgreSQL | 17, in Docker (`docker run … postgres:17`) | **18.7**, a throwaway local cluster on `127.0.0.1:55432` | Docker is not installed on this machine (no `docker` command in Windows or in WSL). PostgreSQL 18.7 binaries were already installed, so a separate, temporary cluster was initialised from them in a scratch folder with local-only trust authentication. The user's own PostgreSQL service and its credentials were not touched. |
| Schema | — | `raw_brightpath` (scratch) | Isolated from any future production schema. |

**Version compatibility.** The scripts use only features available in PostgreSQL 17: identity columns, `tsrange` and `&&`, `make_interval`, `WITH RECURSIVE`, `FILTER`, `string_agg`, and `pg_input_is_valid` (added in PostgreSQL 16). No PostgreSQL 18 feature is used. The results do not depend on the server version, but they were **not** re-run on PostgreSQL 17; doing so with the Docker command in the README is recommended before the results are relied on in the review (§9).

### 2.2 Loading — without correcting anything

[`investigation/sql/load_raw_csv.sql`](../investigation/sql/load_raw_csv.sql):

- creates `raw_brightpath` with one staging table per file;
- stores **every column as `text`**, so values are kept exactly as exported (no trimming, case changes, de-duplication or type coercion);
- adds a file-order `raw_row_no` (line in file = `raw_row_no + 1`);
- loads each CSV with psql's `\copy` (CSV, header on, `raw_row_no` left out), which reads the files on the client side, so the server never needs access to the project folder;
- adds three read-only views that only **cast** or **split** values: `v_sessions`, `v_rate_changes`, and `v_tutor_subjects` (which splits the `"Maths; Science"` cell into rows).

`scheduled_for` and `rescheduled_from` have no time zone in the export. They are kept as local wall-clock timestamps (Africa/Accra, UTC+0), in line with MODEL.md §6.8. February is the half-open period `[2025-02-01, 2025-03-01)`.

Load result (from `investigation/results/load_raw_csv.out.txt`):

```
COPY 41
COPY 2
COPY 4
 staged_table | rows_loaded 
--------------+-------------
 rate_changes |           2
 sessions     |          41
 tutors       |           4
```

Every line of every file was loaded: `sessions.csv` has 42 lines (41 + header), `rate_changes.csv` 3, `tutors.csv` 5.

### 2.3 Investigation principles

- Read-only queries; suspicious rows are **listed**, never deleted, corrected or reinterpreted.
- Where a link must be inferred (for example, which row a reschedule replaced), the inference rule is stated in the query and the number of candidate matches is shown.
- Answers to Q1–Q5 are computed from the data **as exported**. Where the approved model will produce a different figure because of an adopted decision awaiting the manager's confirmation (for example AMB-02), the difference is explained, not applied.

---

## 3. The existing system

| File | Rows | Columns | What it holds | Structure |
|---|---|---|---|---|
| `sessions.csv` | 41 | 13 | One row per booking attempt: student, guardian (name, phone, email), tutor, subject, slot, duration, status, previous slot if rescheduled, the student's **current** hourly rate, and a progress note | One wide row mixes six concerns: student, guardian, tutor, booking, outcome and billing |
| `rate_changes.csv` | 2 | 5 | A manual log of rate changes: student, old rate, new rate, effective date, changed by | A change log, not a rate history: a student with no change has no entry |
| `tutors.csv` | 4 | 2 | Each tutor and a `"; "`-separated list of subjects in one cell | A multi-valued cell (not first normal form) |

Profile (DQ-01):

```
 session_rows | distinct_session_ids | students | guardian_names | tutors_in_sessions | subjects_in_sessions |     first_slot      |      last_slot      
--------------+----------------------+----------+----------------+--------------------+----------------------+---------------------+---------------------
           41 |                   41 |        7 |              7 |                  3 |                    4 | 2025-02-03 16:00:00 | 2025-02-27 17:00:00

   status    | rows 
-------------+------
 COMPLETED   |   33
 NO_SHOW     |    4
 CANCELLED   |    2
 RESCHEDULED |    2
```

Every session falls in February 2025 (DQ-11). Ms Owusu is listed in `tutors.csv` but has no sessions.

### 3.1 Strengths

| Strength | Evidence |
|---|---|
| Field values are well-formed | DQ-00: 0 values fail to parse as integer, timestamp, numeric or date. DQ-06c: all phones are 10 digits starting with 0; all emails have a valid shape. DQ-10b: no padded values. |
| Required fields are complete | DQ-10: 0 missing values in every column except `rescheduled_from` (39 empty — correct, only 2 rows are reschedules) and `progress_notes` (20 empty). |
| Statuses use one vocabulary | DQ-11: 0 rows outside `COMPLETED`, `CANCELLED`, `NO_SHOW`, `RESCHEDULED`; all upper case. |
| Identifiers are unique | DQ-12b: no duplicate `session_id`. |
| Durations and rates are plausible | DQ-11: all durations are 60 minutes; no rate ≤ 0; no rate change where new = old. |
| Names are used consistently | DQ-03a: every tutor and subject in the sessions file appears in `tutors.csv`. DQ-05: each student has exactly one guardian name and phone. |
| Rate changes record effective date and who | `rate_changes.csv` has `effective_from` and `changed_by` for both entries. |
| The reschedule chain is internally consistent | DQ-08c: 0 broken links; both `rescheduled_from` values match exactly one earlier row. |
| Simplicity | Readable in any spreadsheet; no tooling needed to view a row. |

These strengths are at the level of individual values. The weaknesses below are about relationships between rows and files, which a flat export cannot protect.

---

## 4. Data-quality findings

Each finding shows the core of the SQL (the full query is in [`data_quality_checks.sql`](../investigation/sql/data_quality_checks.sql) under the same ID) and the executed result.

### DQ-02 Tutor double-booking

```sql
SELECT a.tutor, a.session_id AS session_a, …, b.session_id AS session_b, …,
       (a.status NOT IN ('CANCELLED','RESCHEDULED') AND b.status NOT IN ('CANCELLED','RESCHEDULED')) AS both_went_ahead
FROM v_sessions a
JOIN v_sessions b
  ON a.tutor = b.tutor AND a.session_id < b.session_id
 AND tsrange(a.scheduled_for, a.scheduled_for + make_interval(mins => a.duration_min))
  && tsrange(b.scheduled_for, b.scheduled_for + make_interval(mins => b.duration_min));
```

```
  tutor   | session_a |   student_a    | subject_a | status_a  | session_b |  student_b  | subject_b | status_b  |    slot_a_start     |    slot_b_start     | both_went_ahead 
----------+-----------+----------------+-----------+-----------+-----------+-------------+-----------+-----------+---------------------+---------------------+-----------------
 Mr Adjei |        39 | Adwoa Frimpong | Maths     | COMPLETED |        40 | Kojo Mensah | Maths     | COMPLETED | 2025-02-25 13:00:00 | 2025-02-25 13:00:00 | t
(1 row)
```

DQ-12d confirms both are billed (rates GHS 80 and 70 in the export). The slots are half-open, so back-to-back sessions (one ending at 16:00, the next starting at 16:00) are correctly **not** reported. DQ-02b: no student is double-booked.

- **Impact.** The centre's records say one tutor taught two students, separately, in the same hour, and both families are billed. At least one of those records is wrong: either a session did not happen as recorded, or one family was billed for a session they did not receive.
- **Risk if it continues.** Nothing in a spreadsheet stops the next one. Q1 (tutor workload) and Q2 (revenue) both count both rows.
- **Design response.** DR-01 / GR-05: an exclusion constraint on `tutoring_session` (same tutor, overlapping half-open slot, status Scheduled or Held) makes the second booking impossible in the database itself. AMB-02 decides how the historical pair is loaded (load 39, reject and document 40).

### DQ-03 Tutor-subject inconsistencies

```sql
SELECT s.tutor, s.subject, count(*) AS sessions, … , string_agg(s.session_id::text, ', ' ORDER BY s.session_id) AS session_ids
FROM v_sessions s
LEFT JOIN v_tutor_subjects ts ON ts.tutor = s.tutor AND ts.subject = s.subject
WHERE ts.tutor IS NULL
GROUP BY s.tutor, s.subject;
```

```
   tutor   | subject | sessions | completed | no_show | cancelled | rescheduled |   session_ids    
-----------+---------+----------+-----------+---------+-----------+-------------+------------------
 Mr Adjei  | English |        4 |         4 |       0 |         0 |           0 | 8, 26, 28, 29
 Mr Adjei  | French  |        3 |         2 |       1 |         0 |           0 | 19, 23, 32
 Mr Tetteh | English |        5 |         5 |       0 |         0 |           0 | 2, 4, 12, 14, 22
 Mr Tetteh | French  |        3 |         2 |       0 |         1 |           0 | 13, 15, 16
 Ms Bonsu  | Science |        3 |         2 |       1 |         0 |           0 | 5, 17, 25

 sessions_with_unlisted_pair | of_which_completed | all_sessions | unlisted_pairs 
-----------------------------+--------------------+--------------+----------------
                          18 |                 15 |           41 |              5
```

DQ-03d: Ms Owusu's two declared subjects (English, French) are never used — she has no sessions at all.

- **Impact.** 44% of sessions (18 of 41) put a tutor in a subject they are not listed for. Either the tutor list is out of date or the sessions are mis-recorded; the files cannot say which. A parent querying a bill or a session's content has no reliable answer.
- **Risk.** Revenue by subject (Q2) and any "who can teach what" decision rest on unverified data. English revenue in particular depends on 9 such sessions.
- **Design response.** DR-08: every session references a `tutor_subject` row through composite FK1. DR-17 / AMB-01 / AMB-28: `tutors.csv` pairs load as `CONFIRMED`; the 5 session-only pairs load as `UNVERIFIED` so history is kept, and new bookings require `CONFIRMED`. The manager decides which unverified pairs are real.

### DQ-04 Historical rate inconsistencies

Rate shown in `sessions.csv` per student (DQ-04a):

```
  student_name   | rows | rates_shown_in_export | first_session | last_session | has_rate_history 
-----------------+------+-----------------------+---------------+--------------+------------------
 Abena Osei      |   10 | 60.00                 | 2025-02-05    | 2025-02-27   | t
 Adwoa Frimpong  |    4 | 80.00                 | 2025-02-07    | 2025-02-25   | f
 Esi Quaye       |    4 | 60.00                 | 2025-02-04    | 2025-02-14   | f
 Fiifi Tetteh    |    4 | 60.00                 | 2025-02-11    | 2025-02-26   | f
 Kojo Mensah     |    7 | 70.00                 | 2025-02-04    | 2025-02-27   | t
 Maimuna Iddrisu |    3 | 60.00                 | 2025-02-05    | 2025-02-26   | f
 Selorm Agbeko   |    9 | 80.00                 | 2025-02-03    | 2025-02-18   | f
```

The rate log against the export (DQ-04b):

```
 student_name | old_rate_ghs | new_rate_ghs | effective_from |   changed_by   | rate_shown_in_export 
--------------+--------------+--------------+----------------+----------------+----------------------
 Abena Osei   |        50.00 |        60.00 | 2025-02-15     | Centre manager | 60.00
 Kojo Mensah  |        60.00 |        70.00 | 2025-02-15     | Centre manager | 70.00
```

Rows whose exported rate differs from the rate in force on the session date (DQ-04c):

```sql
SELECT s.session_id, s.student_name, s.scheduled_for::date AS session_date, s.status,
       s.hourly_rate_ghs AS rate_in_export,
       CASE WHEN s.scheduled_for::date < r.effective_from THEN r.old_rate_ghs ELSE r.new_rate_ghs END AS rate_in_force, …
FROM v_sessions s JOIN v_rate_changes r ON r.student_name = s.student_name
WHERE s.hourly_rate_ghs <> CASE WHEN s.scheduled_for::date < r.effective_from THEN r.old_rate_ghs ELSE r.new_rate_ghs END;
```

```
 session_id | student_name | session_date |   status    | rate_in_export | rate_in_force | overstated_by 
------------+--------------+--------------+-------------+----------------+---------------+---------------
          3 | Kojo Mensah  | 2025-02-04   | COMPLETED   |          70.00 |         60.00 |         10.00
          6 | Abena Osei   | 2025-02-05   | COMPLETED   |          60.00 |         50.00 |         10.00
          9 | Kojo Mensah  | 2025-02-06   | COMPLETED   |          70.00 |         60.00 |         10.00
         12 | Abena Osei   | 2025-02-10   | COMPLETED   |          60.00 |         50.00 |         10.00
         14 | Abena Osei   | 2025-02-11   | COMPLETED   |          60.00 |         50.00 |         10.00
         36 | Abena Osei   | 2025-02-12   | RESCHEDULED |          60.00 |         50.00 |         10.00
         37 | Abena Osei   | 2025-02-13   | RESCHEDULED |          60.00 |         50.00 |         10.00
```

DQ-04d: no student has more than one logged change, so there is no chain of changes to check for continuity.

- **Impact.** Read directly, the session export overcharges 5 completed sessions by GHS 10 each (GHS 50 in February). The export overwrites history: the rate column always shows today's rate, as `BUSINESS_QUESTIONS.md` warns.
- **Risk.** Any bill or report built from the session file alone is wrong for every student whose rate has changed, and the error grows with each rate change. For 5 of 7 students there is no log at all, so a past change for them would be undetectable (W4).
- **Design response.** HR-01/HR-02/DR-04: `student_rate` keeps every rate with its `effective_from` (UK1 `UNIQUE (student_id, effective_from)`). HR-09/DR-16/DR-18 / AMB-24: each attended participation records `applied_student_rate_id` and `applied_hourly_rate_ghs`, fixed when billed. AMB-03: opening rates for students without a logged change are loaded with an assumed effective date, labelled as assumed.

### DQ-05 Repeated student and guardian details

```
 session_rows | distinct_guardian_records | guardian_values_stored | guardian_values_needed 
--------------+---------------------------+------------------------+------------------------
           41 |                         7 |                    123 |                     21
```

Each student's guardian name, phone and email are repeated on every one of their rows (3 to 10 copies per student, DQ-05).

- **Impact.** 102 of the 123 guardian values are redundant copies. A change of phone number must be made on every row of that student, in every future export.
- **Risk.** Copies drift apart (DQ-06 shows the first case). Contact details are also exposed on every session row, to anyone who handles the session log.
- **Design response.** FR-01 / AMB-08: `guardian` holds each contact once; `student_guardian` links students and guardians (M:N with a primary contact). Sessions reference the student only.

### DQ-06 Duplicate or inconsistent guardian contact information

```
 student_name | guardian_name | guardian_phone |    guardian_email    | rows | session_ids 
--------------+---------------+----------------+----------------------+------+-------------
 Fiifi Tetteh | Mr Tetteh     | 0559990004     | tetteh.g@example.com |    3 | 13, 18, 26
 Fiifi Tetteh | Mr Tetteh     | 0559990004     | TETTEH.G@example.com |    1 | 41
```

```
   name    |          role_1          | role_2 
-----------+--------------------------+--------
 Mr Tetteh | guardian of Fiifi Tetteh | tutor
```

DQ-06b: no phone or email is shared between different students. DQ-06c: 1 email contains upper case; all formats are otherwise valid.

- **Impact.** Row 41 records the same guardian's email in a different case. Email addresses are case-insensitive in practice, so this is one guardian — but a system that compares text exactly will see two. Separately, Fiifi Tetteh's guardian and a tutor are both recorded as "Mr Tetteh"; the export uses names as identifiers, so the two cannot be told apart by name.
- **Risk.** Messages sent to "both" addresses, duplicate guardian records after any import, and reports that join on names silently mixing a tutor with a parent.
- **Design response.** DR-14 / AMB-22: guardian emails unique regardless of case. AMB-25 / AMB-09: surrogate keys for every person, names stored as recorded; the guardian and the tutor are different rows in different tables.

### DQ-07 Attendance patterns

By student (all rows):

```
  student_name   | rows | completed | no_show | cancelled | rescheduled 
-----------------+------+-----------+---------+-----------+-------------
 Selorm Agbeko   |    9 |         5 |       2 |         2 |           0
 Abena Osei      |   10 |         7 |       1 |         0 |           2
 Kojo Mensah     |    7 |         6 |       1 |         0 |           0
 Adwoa Frimpong  |    4 |         4 |       0 |         0 |           0
 Esi Quaye       |    4 |         4 |       0 |         0 |           0
 Fiifi Tetteh    |    4 |         4 |       0 |         0 |           0
 Maimuna Iddrisu |    3 |         3 |       0 |         0 |           0
```

By tutor:

```
   tutor   | rows | completed | no_show | cancelled | rescheduled 
-----------+------+-----------+---------+-----------+-------------
 Mr Adjei  |   15 |        14 |       1 |         0 |           0
 Mr Tetteh |   15 |        12 |       0 |         1 |           2
 Ms Bonsu  |   11 |         7 |       3 |         1 |           0
```

Recurring weekly slot (DQ-07c):

```
 student_name  |   tutor   | subject | weekly_slot |                         occurrences                          
---------------+-----------+---------+-------------+--------------------------------------------------------------
 Abena Osei    | Mr Tetteh | Science | Wed 18:00   | 2025-02-12 RESCHEDULED; 2025-02-19 COMPLETED
 Selorm Agbeko | Ms Bonsu  | English | Tue 14:00   | 2025-02-04 NO_SHOW; 2025-02-11 CANCELLED; 2025-02-18 NO_SHOW
```

- **Finding.** Selorm Agbeko's Tuesday 14:00 English slot with Ms Bonsu was missed three weeks running (no-show, cancelled, no-show). Ms Bonsu has the most non-delivered sessions (3 no-shows, 1 cancellation of 11). (Abena's Wednesday 18:00 match is coincidental: 02-19 18:00 is the end of her reschedule chain.)
- **Limitation.** The export cannot say **who** cancelled (centre, tutor or family) or why, so "cancelled" may not mean the student was at fault (AMB-07). Attendance is one value per session row, which works only while every session has one student.
- **Design response.** FR-06 / FR-07 / HR-07: `session_participant.attendance_status` per student; `tutoring_session` keeps the session status and cancellation details (who, when, on whose behalf — DR-11).

### DQ-08 Rescheduling chains

Links (DQ-08a):

```
 session_id |    scheduled_for    |   status    |  rescheduled_from   | predecessor_session_id | predecessor_status | candidate_predecessors 
------------+---------------------+-------------+---------------------+------------------------+--------------------+------------------------
         37 | 2025-02-13 18:00:00 | RESCHEDULED | 2025-02-12 18:00:00 |                     36 | RESCHEDULED        |                      1
         38 | 2025-02-19 18:00:00 | COMPLETED   | 2025-02-13 18:00:00 |                     37 | RESCHEDULED        |                      1
```

Reconstructed chain (DQ-08b, recursive):

```
 head_id | step | session_id | student_name |   tutor   | subject |    scheduled_for    |   status    
---------+------+------------+--------------+-----------+---------+---------------------+-------------
      36 |    1 |         36 | Abena Osei   | Mr Tetteh | Science | 2025-02-12 18:00:00 | RESCHEDULED
      36 |    2 |         37 | Abena Osei   | Mr Tetteh | Science | 2025-02-13 18:00:00 | RESCHEDULED
      36 |    3 |         38 | Abena Osei   | Mr Tetteh | Science | 2025-02-19 18:00:00 | COMPLETED
```

DQ-08c: 0 inconsistencies (no orphan `RESCHEDULED` rows, no replaced row with another status, no unmatched `rescheduled_from`). DQ-08d: `rescheduled_from` is the **only** reschedule column.

- **Impact.** One logical session appears as three rows with three IDs. Its identity is lost: nothing in the file says rows 36, 37 and 38 are the same session; the link is inferred by matching a date-time. Who moved it, when the change was made, why, and at whose request are not recorded.
- **Risk.** If two of a student's sessions with the same tutor and subject ever share a start time, the link becomes ambiguous. Row counts overstate bookings (41 rows describe 39 distinct sessions). Disputes (Q4) cannot be settled on who requested the change.
- **Design response.** FR-05 / HR-03 / HR-04 / AMB-20: one `tutoring_session` row keeps its identity; each move is a `session_reschedule` row with `sequence_no`, from-slot, to-slot, `requested_by_party`, `reason`, `rescheduled_by` and `recorded_at`.

### DQ-09 Progress-note inconsistencies

Notes by status (DQ-09a): only `COMPLETED` rows carry notes (21 of 33); none of the 8 non-completed rows has one (DQ-09d: 0 rows).

The same text reused (DQ-09b):

```
                 progress_notes                 | times_used | students |            subjects             |        session_ids         
------------------------------------------------+------------+----------+---------------------------------+----------------------------
 Struggled with essay structure.                |          8 |        6 | English, French, Maths, Science | 5, 6, 7, 8, 14, 19, 28, 40
 Needs more practice reading aloud.             |          5 |        4 | English, French, Science        | 9, 12, 13, 20, 29
 Excellent progress, ahead of the class.        |          4 |        3 | French, Maths, Science          | 16, 24, 27, 32
 Fractions now solid; start decimals next week. |          4 |        4 | English, Science                | 2, 4, 17, 18
```

Notes that do not fit the subject (DQ-09c, keyword heuristic — for human review, not proof):

```
 session_id |  student_name   | subject |  status   |                 progress_notes                 | topic_suggested_by_note 
------------+-----------------+---------+-----------+------------------------------------------------+-------------------------
          2 | Esi Quaye       | English | COMPLETED | Fractions now solid; start decimals next week. | Maths
          4 | Selorm Agbeko   | English | COMPLETED | Fractions now solid; start decimals next week. | Maths
          5 | Selorm Agbeko   | Science | COMPLETED | Struggled with essay structure.                | English/French
         17 | Adwoa Frimpong  | Science | COMPLETED | Fractions now solid; start decimals next week. | Maths
         18 | Fiifi Tetteh    | Science | COMPLETED | Fractions now solid; start decimals next week. | Maths
         20 | Maimuna Iddrisu | Science | COMPLETED | Needs more practice reading aloud.             | English/French
         40 | Kojo Mensah     | Maths   | COMPLETED | Struggled with essay structure.                | English/French
```

DQ-09e: there is no column for who wrote a note or when.

- **Impact.** All 21 notes are one of four sentences; "fractions … decimals" appears on English and Science sessions and "essay structure" on a Maths session. Notes look copied or placeholder text, and nobody can be asked about them because no author is recorded. Row 40 (the double-booked session) carries an unrelated note.
- **Risk.** Parents receive progress feedback that may describe another subject or another child. The notes cannot be used as evidence of what was taught.
- **Design response.** FR-09 / DR-15 / DR-19 / AMB-10: `progress_note` belongs to one `session_participant` (composite FK1), only for an attended student, with `recorded_by` and `recorded_at`. The existing notes are loaded as recorded; their reliability is flagged, not corrected (AMB-10).

### DQ-10 Missing or incomplete information

```
 session_id | student_name | guardian_name | guardian_phone | guardian_email | tutor | subject | scheduled_for | duration_min | status | rescheduled_from | hourly_rate_ghs | progress_notes 
------------+--------------+---------------+----------------+----------------+-------+---------+---------------+--------------+--------+------------------+-----------------+----------------
          0 |            0 |             0 |              0 |              0 |     0 |       0 |             0 |            0 |      0 |               39 |               0 |             20
```

No value is missing where one is required. What is missing is **information the files have no place for**: who cancelled and why; who rescheduled, when and why; who wrote each note and when; when a rate change was recorded (as opposed to when it took effect); and any rate history for 5 of 7 students. 12 of 33 completed sessions have no progress note; whether a note is required is not stated by the business.

### DQ-11 Invalid or unexpected statuses and values

```
                  issue                   | rows 
------------------------------------------+------
 status not in the four documented values |    0
 status not upper case                    |    0
 duration not 60 minutes                  |    0
 duration <= 0                            |    0
 rate <= 0                                |    0
 rate change with new = old               |    0
 session after "today" (2025-02-28)       |    0
 session before February 2025             |    0
```

No invalid values. The concern is not the vocabulary but what one status column must express: `RESCHEDULED` describes a booking event, `NO_SHOW` a student's attendance, `CANCELLED` and `COMPLETED` a session. With group sessions these need to be separate (§5.11, AMB-17).

### DQ-12 Other anomalies

**Rows are not in date order (DQ-12a).** Rows 33–41 were added after row 32 but take place earlier (e.g. row 33 is 2025-02-04):

```
 session_id |    scheduled_for    |   status    | lower_id_that_is_later 
------------+---------------------+-------------+------------------------
         33 | 2025-02-04 14:00:00 | NO_SHOW     |                     32
         34 | 2025-02-11 14:00:00 | CANCELLED   |                     32
         35 | 2025-02-18 14:00:00 | NO_SHOW     |                     32
         36 | 2025-02-12 18:00:00 | RESCHEDULED |                     35
         37 | 2025-02-13 18:00:00 | RESCHEDULED |                     35
         38 | 2025-02-19 18:00:00 | COMPLETED   |                     32
         39 | 2025-02-25 13:00:00 | COMPLETED   |                     32
         40 | 2025-02-25 13:00:00 | COMPLETED   |                     32
         41 | 2025-02-26 14:00:00 | COMPLETED   |                     32
```

`session_id` therefore says nothing reliable about when a booking was made. This matters for AMB-02, which uses the lower ID (39) as the only available evidence of which double booking came first — and should be read with that caution.

**Rate changes are attributed to a role, not a person (DQ-12c):** both entries say `Centre manager`.

---

## 5. Assessment by area

Each area lists the weakness, its evidence, business impact, the risk if it continues, and the design response. "Evidence" refers to the findings in §4.

| Area | Weakness | Evidence | Business impact | Risk if it continues | Approved design response |
|---|---|---|---|---|---|
| **5.1 Data organisation** | One wide session row mixes student, guardian, tutor, booking, outcome and billing; subjects are a list in one cell; people are identified by name | §3; DQ-01; DQ-06d | Every question needs text matching across files; a name change or a shared name breaks joins | Reports silently mis-join (e.g. tutor "Mr Tetteh" vs guardian "Mr Tetteh") | 3NF relations with surrogate keys (MODEL.md §6.2, AMB-25); `tutor_subject` replaces the multi-valued cell |
| **5.2 Duplication** | Guardian details copied on every session; rate copied on every session | DQ-05b: 123 values vs 21 needed; DQ-04a | Each contact change means editing many rows | Copies drift apart | `guardian` + `student_guardian`; rate only in `student_rate` (and the billed snapshot, deliberately — HR-09) |
| **5.3 Consistency** | Nothing enforces agreement between rows or files | DQ-02 double booking; DQ-03 18 unlisted pairs; DQ-06a email case | Contradictory records reach bills and reports | Each new booking or edit can add another contradiction | FKs, unique keys, check constraints, DR-01 exclusion constraint, DR-08/DR-17 |
| **5.4 Historical preservation** | The export overwrites the rate with today's value; only changes are logged; a reschedule overwrites nothing but loses identity | DQ-04c 7 rows overstated; DQ-04a 5 students with no history; DQ-08 | Past bills cannot be reproduced from the session file | Every future rate change makes more history wrong | `student_rate` (HR-01, HR-02, DR-04); applied-rate snapshot (HR-09); `session_reschedule` (HR-03) |
| **5.5 Booking integrity** | No rule prevents a tutor being in two places, or teaching an unlisted subject | DQ-02a; DQ-03c | A family billed for a session the tutor could not have given in full | The rule the business must enforce ("never booked for two students in the same slot") depends on staff memory | DR-01 / DR-02 / DR-03 / GR-05 exclusion constraint; DR-08 / DR-17 |
| **5.6 Attendance tracking** | One status per row; no record of who cancelled | DQ-07; DQ-10 | Q3 cannot separate a family's cancellation from the centre's | Students flagged for "slipping" because the centre cancelled | `session_participant.attendance_status` (FR-07); cancellation party and actor on `tutoring_session` (FR-06, DR-11, AMB-07) |
| **5.7 Rate management** | Rate log covers 2 of 7 students; no record of when an entry was made; "Centre manager" is a role | DQ-04a/b; DQ-12c | The rate for most students on a past date is an assumption | Unlogged changes are invisible; disputes cannot be settled | `student_rate` for every student (AMB-03 opening rates), `authorized_by` a `staff_user`, `recorded_at` separate from `effective_from` (HR-06) |
| **5.8 Rescheduling records** | A reschedule is a new row linked by date-time only; no who/when/why | DQ-08a/b/d | Disputed bills (Q4) cannot show who requested a change | Ambiguous chains once slots repeat; booking counts overstated | `session_reschedule` with `sequence_no` and actor (FR-05, HR-03, HR-04, AMB-20) |
| **5.9 Auditability** | No column records who created or changed any session, note or contact | DQ-08d; DQ-09e; DQ-12c | No accountability for edits; corrections leave no trace | A wrong figure cannot be traced to its cause | `audit_log` (append-only, DR-13, HR-05, HR-08, AMB-13); actor columns referencing `staff_user` (FR-13) |
| **5.10 Reporting capability** | All five questions are answerable only by inference, cross-file text matching and stated assumptions | §6 | Answers need an analyst; two people could get different figures | Management decisions on wrong numbers (e.g. revenue overstated GHS 50 in February from the export rate) | RR-01..06 queries on keyed relations; local-time reporting (RR-06, HR-10) |
| **5.11 Future group sessions** | One student per row; session status and attendance are the same field | §3; DQ-11 | A group session would be several rows that look like a double booking — DQ-02 would flag it | Group sessions either break the tutor rule or lose per-student attendance and billing | `session_participant` (GR-02), `max_participants` (GR-06, DR-09 lock-and-count), per-student billing (GR-03), withdrawal (FR-11, GR-04) |

---

## 6. Business questions Q1–Q5

All queries are in [`business_questions.sql`](../investigation/sql/business_questions.sql); the full output is in [`business_questions.out.txt`](../investigation/results/business_questions.out.txt). Wording and reporting period are taken from `BUSINESS_QUESTIONS.md`: *today is 2025-02-28; "last month" means February 2025.*

**Rate rule used by Q2, Q4 and Q5.** For a student and a date: (1) the `new_rate` of the latest logged change effective on or before the date; otherwise (2) the `old_rate` of the earliest change effective after the date; otherwise (3) the rate shown in `sessions.csv`, which the export says is the student's **current** rate (assumption A-2).

### Q1 — How many sessions did each tutor deliver last month?

*"Completed sessions per tutor in February. Include tutors who delivered none."*

```sql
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
```

```
   tutor   | completed_sessions | of_which_subject_not_in_tutors_csv | of_which_in_double_booked_slot 
-----------+--------------------+------------------------------------+--------------------------------
 Mr Adjei  |                 14 |                                  6 |                              2
 Mr Tetteh |                 12 |                                  7 |                              0
 Ms Bonsu  |                  7 |                                  2 |                              0
 Ms Owusu  |                  0 |                                  0 |                              0
```

**In plain language.** In February Mr Adjei completed 14 sessions, Mr Tetteh 12, Ms Bonsu 7 and Ms Owusu none (she is on the tutor list but has no sessions).

**Assumptions and limitations.**
- "Delivered" = status `COMPLETED`. `RESCHEDULED`, `CANCELLED` and `NO_SHOW` rows are not deliveries.
- Starting from `tutors.csv` (outer join) is what makes Ms Owusu appear with 0; starting from the sessions file would omit her.
- Mr Adjei's 14 **includes both** double-booked sessions (39 and 40). The approved model loads only one (AMB-02), so the production answer is expected to be **13** — the figure recorded in MODEL.md §6.5, which is marked as depending on AMB-02. The raw-data answer and the model's expected answer differ by exactly that one row; MODEL.md does not need changing.
- 15 of the 33 completed sessions are in tutor–subject pairs not on the tutor list (6 + 7 + 2). They are counted, because the question is about sessions delivered, not about qualification.

**Can the CSV structure answer it reliably?** Partly. The count is reproducible, but it needs the tutor list from a second file to include zero-session tutors, it relies on tutor names matching exactly, and it counts a double booking the business says is impossible.

### Q2 — Which subjects bring in the most revenue?

*"Revenue by subject for completed sessions in February, charged at the rate that applied on the day of each session."*

```sql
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
       … AS export_overstates_by_ghs,
       count(*) FILTER (WHERE NOT p.rate_from_log)                      AS sessions_priced_from_export_only,
       … AS sessions_with_unlisted_tutor_subject,
       … AS sessions_in_double_booked_slot
FROM priced p
GROUP BY p.subject
ORDER BY revenue_ghs DESC, p.subject;
```

```
 subject | completed_sessions | revenue_ghs | revenue_at_export_rate_ghs | export_overstates_by_ghs | sessions_priced_from_export_only | sessions_with_unlisted_tutor_subject | sessions_in_double_booked_slot 
---------+--------------------+-------------+----------------------------+--------------------------+----------------------------------+--------------------------------------+--------------------------------
 English |                 11 |      700.00 |                     730.00 |                    30.00 |                                6 |                                    9 |                              0
 Science |                  9 |      620.00 |                     630.00 |                    10.00 |                                6 |                                    2 |                              0
 French  |                  7 |      440.00 |                     450.00 |                    10.00 |                                5 |                                    4 |                              0
 Maths   |                  6 |      410.00 |                     410.00 |                     0.00 |                                3 |                                    0 |                              2

 completed_sessions | revenue_ghs | revenue_at_export_rate_ghs 
--------------------+-------------+----------------------------
                 33 |     2170.00 |                    2220.00
```

Sessions priced differently from the exported rate:

```
 session_id | subject | student_name | session_date | rate_in_export | rate_in_force 
------------+---------+--------------+--------------+----------------+---------------
          3 | Science | Kojo Mensah  | 2025-02-04   |          70.00 |         60.00
          6 | English | Abena Osei   | 2025-02-05   |          60.00 |         50.00
          9 | French  | Kojo Mensah  | 2025-02-06   |          70.00 |         60.00
         12 | English | Abena Osei   | 2025-02-10   |          60.00 |         50.00
         14 | English | Abena Osei   | 2025-02-11   |          60.00 |         50.00
```

**Calculation.** For each completed February session: charge = rate in force on the session's local date × `duration_min` / 60 (AMB-19; every session is 60 minutes, so the charge equals the hourly rate). Sum per subject. A change effective 2025-02-15 applies to sessions on or after 15 February.

**In plain language.** English brought in the most (GHS 700 from 11 sessions), then Science (GHS 620), French (GHS 440) and Maths (GHS 410). February total: GHS 2,170. Using the rate printed in the session file instead would give GHS 2,220 — GHS 50 too much, from five sessions before 15 February.

**Uncertainties affecting the result.**
1. **Rate history is incomplete (A-2).** 20 of 33 sessions belong to the five students with no logged rate change; they are priced at the rate the export calls "current". If any of those rates changed during February without being logged, these figures are wrong and nothing in the files can reveal it.
2. **Subject labels are unverified.** 15 sessions are in unlisted tutor–subject pairs, including **9 of English's 11**. If those sessions were mis-labelled, revenue would move between subjects and English's first place is not secure.
3. **The double booking is in Maths.** Maths includes both session 39 (GHS 80) and session 40 (GHS 70). Removing either, as AMB-02 does for 40, would lower Maths to GHS 340 (or 330 if 39 were dropped) — arithmetic on the rows above, not a separate query. Maths stays last either way.
4. **No-shows are not revenue** (AMB-18): the four `NO_SHOW` rows are excluded because the question says "completed".
5. **Session date** is the local calendar date of `scheduled_for`; the export has no time zone (A-1).

**Can the CSV structure answer it reliably?** No. The session file's own rate column gives the wrong answer; a correct answer needs a second file and an inferred rule, and is then still only as complete as a two-row change log.

### Q3 — Which students are slipping on attendance?

*"Students with two or more sessions in February that were cancelled or missed (no-show)."*

```sql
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
```

```
 student_name  | cancelled | no_show | missed_total | rescheduled_not_counted | completed 
---------------+-----------+---------+--------------+-------------------------+-----------
 Selorm Agbeko |         2 |       2 |            4 |                       0 |         5
```

Evidence — every February cancelled or no-show row:

```
 session_id | student_name  |   tutor   | subject |    scheduled_for    |  status   
------------+---------------+-----------+---------+---------------------+-----------
         23 | Abena Osei    | Mr Adjei  | French  | 2025-02-19 17:00:00 | NO_SHOW
         25 | Kojo Mensah   | Ms Bonsu  | Science | 2025-02-20 16:00:00 | NO_SHOW
         33 | Selorm Agbeko | Ms Bonsu  | English | 2025-02-04 14:00:00 | NO_SHOW
         34 | Selorm Agbeko | Ms Bonsu  | English | 2025-02-11 14:00:00 | CANCELLED
         15 | Selorm Agbeko | Mr Tetteh | French  | 2025-02-11 17:00:00 | CANCELLED
         35 | Selorm Agbeko | Ms Bonsu  | English | 2025-02-18 14:00:00 | NO_SHOW
```

**How it was counted.** Each February row with status `CANCELLED` or `NO_SHOW` counts once for its student. `RESCHEDULED` rows are **not** counted: a reschedule moves a session that then goes ahead, so it is not a missed session (AMB-06). They are shown in their own column so the exclusion is visible.

**In plain language.** Only Selorm Agbeko had two or more: two cancellations and two no-shows — four missed sessions out of nine. Three of the four are the same Tuesday 14:00 English slot with Ms Bonsu.

**Why the reschedule rule matters here.** Abena Osei has 1 no-show and 2 `RESCHEDULED` rows. Counting reschedules as missed would wrongly give her 3 and add her to the list.

**Assumptions and limitations.** The export does not record who cancelled. If the centre or a tutor cancelled session 15 or 34, counting it against Selorm overstates his non-attendance (AMB-07). Session 15 is also in an unlisted tutor–subject pair (Mr Tetteh, French).

**Can the CSV structure answer it reliably?** Yes for the rule as written, because statuses are complete and consistent. It cannot answer the business intent ("is the *student* slipping?") reliably, because it cannot separate a family cancellation from a centre cancellation.

### Q4 — A session's full history, for a disputed bill

*"For Abena Osei's Science session that finally took place on 2025-02-19, every time it was rescheduled, and the rate she was charged."*

```sql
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
    SELECT c.*, row_number() OVER (ORDER BY c.steps_back DESC) AS event_no, count(*) OVER () AS events
    FROM chain c
)
SELECT o.event_no, … AS event, o.session_id, o.tutor, o.scheduled_for, o.status,
       o.rescheduled_from AS moved_from,
       … /* rate rule above */ AS rate_in_force_on_this_date,
       o.hourly_rate_ghs AS rate_shown_in_export
FROM ordered o
ORDER BY o.event_no;
```

```
 event_no |            event             | session_id |   tutor   |    scheduled_for    |   status    |     moved_from      | rate_in_force_on_this_date | rate_shown_in_export 
----------+------------------------------+------------+-----------+---------------------+-------------+---------------------+----------------------------+----------------------
        1 | original booking             |         36 | Mr Tetteh | 2025-02-12 18:00:00 | RESCHEDULED | (null)              |                      50.00 |                60.00
        2 | reschedule 1                 |         37 | Mr Tetteh | 2025-02-13 18:00:00 | RESCHEDULED | 2025-02-12 18:00:00 |                      50.00 |                60.00
        3 | final session (reschedule 2) |         38 | Mr Tetteh | 2025-02-19 18:00:00 | COMPLETED   | 2025-02-13 18:00:00 |                      60.00 |                60.00
```

```
 session_id | session_date | times_rescheduled | originally_booked_for | rate_change_effective_from | old_rate_ghs | new_rate_ghs | rate_charged_ghs_per_hour | duration_min | amount_charged_ghs 
------------+--------------+-------------------+-----------------------+----------------------------+--------------+--------------+---------------------------+--------------+--------------------
         38 | 2025-02-19   |                 2 | 2025-02-12 18:00:00   | 2025-02-15                 |        50.00 |        60.00 |                     60.00 |           60 |              60.00
```

**In plain language.** The session was originally booked for Wednesday 12 February at 18:00 with Mr Tetteh. It was moved to Thursday 13 February at 18:00, then moved again to Wednesday 19 February at 18:00, when it took place. It was rescheduled twice. It took place after Abena's rate rose from GHS 50 to GHS 60 (effective 15 February), so she was charged **GHS 60 for the hour**. Had it gone ahead on either earlier date, the rate would have been GHS 50 — the likely source of the dispute.

**Assumptions and limitations.**
- The rate charged is the rate in force on the date the session **actually took place**, as the question says (AMB-04).
- The chain is **inferred**: rows are linked because one row's `rescheduled_from` equals another row's `scheduled_for` for the same student, tutor and subject. Each link had exactly one candidate (DQ-08a), so the inference is unambiguous here.
- The export cannot show who requested each move, when it was made or why. A dispute about whether the family or the centre caused the delay — and so whether the old rate should be honoured — cannot be settled from the records.
- The export's rate column shows 60 on all three rows; it happens to be right for the final session but is wrong for the two earlier dates (DQ-04c).

**Can the CSV structure answer it reliably?** Only partly. The dates can be reconstructed because this chain happens to be clean; the business facts a disputed bill needs (who, when, why) do not exist.

### Q5 — What was a student's rate on a given date?

*"For example, Kojo Mensah on 2025-02-10."*

```sql
SELECT student_name, old_rate_ghs, new_rate_ghs, effective_from, changed_by
FROM v_rate_changes WHERE student_name = 'Kojo Mensah' ORDER BY effective_from;

SELECT 'Kojo Mensah'::text AS student_name, DATE '2025-02-10' AS on_date,
       COALESCE(
         (SELECT r.new_rate_ghs FROM v_rate_changes r
           WHERE r.student_name = 'Kojo Mensah' AND r.effective_from <= DATE '2025-02-10'
           ORDER BY r.effective_from DESC LIMIT 1),
         (SELECT r.old_rate_ghs FROM v_rate_changes r
           WHERE r.student_name = 'Kojo Mensah' AND r.effective_from >  DATE '2025-02-10'
           ORDER BY r.effective_from ASC LIMIT 1),
         (SELECT DISTINCT s.hourly_rate_ghs FROM v_sessions s WHERE s.student_name = 'Kojo Mensah')
       ) AS hourly_rate_ghs,
       … AS how_established,
       (SELECT DISTINCT s.hourly_rate_ghs FROM v_sessions s WHERE s.student_name = 'Kojo Mensah') AS rate_shown_in_sessions_csv;
```

```
 student_name | old_rate_ghs | new_rate_ghs | effective_from |   changed_by   
--------------+--------------+--------------+----------------+----------------
 Kojo Mensah  |        60.00 |        70.00 | 2025-02-15     | Centre manager

 student_name |  on_date   | hourly_rate_ghs |                    how_established                    | rate_shown_in_sessions_csv 
--------------+------------+-----------------+-------------------------------------------------------+----------------------------
 Kojo Mensah  | 2025-02-10 |           60.00 | old_rate of the first change effective after the date |                      70.00
```

**How it was established.** Kojo has one logged change: GHS 60 → GHS 70, effective 2025-02-15. 10 February is before that date, so the rate in force was the change's `old_rate`: **GHS 60 per hour**.

**Assumptions and limitations.**
- The answer comes from the `old_rate` of a *later* change. The log does not say when the GHS 60 rate started; it is assumed to have applied from before his first February session (2025-02-04) until 14 February (AMB-03).
- Reading `sessions.csv` alone gives GHS 70 — wrong for 10 February.
- `effective_from` is a calendar date with no time; a change "effective 15 February" is taken to apply to the whole of that day.

**Can the CSV structure answer it reliably?** Only for the two students who appear in the rate log, and only for dates near a logged change. For the other five students the only available figure is the "current" rate, which cannot be confirmed for any past date.

---

## 7. Performance assessment

### 7.1 What can and cannot be measured

**No benchmark evidence is available for the existing system.** The existing system is a set of CSV exports maintained by hand; there is no running application, query log, timing data or resource measurement to analyse. No response times, throughput figures or resource figures are given in this report, and none should be inferred from it.

The scratch PostgreSQL load is an investigation tool, not the existing system; its query times would describe neither the current process nor the future production system, so they were not used as performance evidence. For scale: the three files total 5,751 bytes (`sessions.csv` 5,477, `rate_changes.csv` 155, `tutors.csv` 119) — far too small for runtime speed to be the problem.

The assessment below is therefore about **data quality and operational performance**: the effort, error rate and risk of running the business on these records.

### 7.2 Operational assessment

| Topic | Finding | Evidence |
|---|---|---|
| **Reporting limitations** | Every business question needs at least two files joined on names, plus an inferred rule (rate lookup, reschedule chain, zero-session tutors). Three of five (Q2, Q4, Q5) give a wrong answer if read from the session file alone. Answers depend on an analyst choosing the same rules each time. | §6; DQ-04c |
| **Data-maintenance overhead** | A guardian's contact change touches every row of that student (up to 10 rows here); each new session repeats 3 guardian values and a rate. Rate history must be kept in a second, manual log. | DQ-05, DQ-05b (123 values stored vs 21 needed) |
| **Risk of inconsistent records** | Nothing prevents contradictions between rows or files; four classes are already present in one month of data — a double booking, 18 sessions in unlisted subject pairs, exported rates that disagree with the rate log, and a guardian email stored two ways. | DQ-02, DQ-03, DQ-04c, DQ-06a |
| **Difficulty of reconstructing history** | Past rates must be rebuilt from a change log covering 2 of 7 students; a reschedule chain must be rebuilt by matching date-times; who did anything, and when, cannot be rebuilt at all. | DQ-04a, DQ-08, DQ-09e, DQ-12c |
| **Risk of concurrent booking operations** | A file has no transactional control: two staff members booking the same tutor and slot at the same time will both succeed, and the clash is found only later, if at all. The double booking in the data (sessions 39 and 40, rows added out of date order) is the kind of result this produces; the files cannot show whether it came from concurrent editing or from a single mistake. Group sessions will add a second race: two staff adding the last student to the same group. | DQ-02a, DQ-12a; MODEL.md §6.7 |

### 7.3 What the approved design changes, and what will need measuring later

- Constraints run inside the database, in the same transaction as the change; they remove the classes of error above regardless of how many people edit at once (DR-01 exclusion constraint; DR-09 lock-and-count for group capacity).
- Runtime performance of the new schema should be measured once it exists, against realistic volumes, before any claim is made. Measurement is out of scope here.

---

## 8. Recommendations mapped to the approved design

No new features are introduced; each recommendation is an element of the approved `MODEL.md`.

| Weakness | Recommendation (approved design) | Entities / relationships | Rules |
|---|---|---|---|
| W1 Double booking | Enforce the tutor rule in the database with an exclusion constraint on overlapping half-open slots for Scheduled/Held sessions. Load session 39 and record session 40 as the rejected double booking. | `tutoring_session` | DR-01, DR-02, DR-03, GR-05; AMB-02, AMB-11, AMB-12 |
| W2 Unlisted tutor-subject pairs | Every session references a recorded qualification; session-only pairs are kept as `UNVERIFIED`; new bookings need `CONFIRMED`; the manager confirms or corrects the 5 pairs. | `tutor_subject` (FK1 from `tutoring_session`), `staff_user` confirms | DR-08, DR-17; AMB-01, AMB-28 |
| W3 Wrong historical rate in the export | Store rates only as effective-dated history; record the rate actually billed on each attended participation; never derive a past charge from a "current" rate. | `student_rate` (UK1, UK2), `session_participant` (applied rate, FK1) | HR-01, HR-02, HR-09, DR-04, DR-16, DR-18; AMB-04, AMB-24 |
| W4 Incomplete rate history | Give every student an opening `student_rate` row at load time, with its effective date labelled as assumed; separate `effective_from` from `recorded_at`; record the authorising staff user. | `student_rate`, `staff_user` | HR-05, HR-06; AMB-03, AMB-23 |
| W5 Repeated guardian details | Store each guardian once and link students to guardians. Compare emails case-insensitively. | `guardian`, `student_guardian`, `student` | FR-01, DR-14; AMB-08, AMB-22 |
| W6 Unreliable, unattributed notes | Attach each note to one student's participation, only when attended, with author and time. Load existing notes as recorded and flag their reliability rather than correcting them. | `progress_note` → `session_participant` (FK1), `staff_user` | FR-09, DR-15, DR-19; AMB-10 |
| W7 Reschedule = new row | Keep one session identity; record each move in sequence with from/to slot, who requested it, why, who recorded it and when. | `tutoring_session`, `session_reschedule` | FR-05, HR-03, HR-04; AMB-20 |
| W8 One status for session and attendance | Separate session status (Scheduled / Held / Cancelled) from per-student attendance (Booked / Attended / No-show / Withdrawn); record who cancelled. | `tutoring_session`, `session_participant` | FR-06, FR-07, DR-11, HR-07; AMB-06, AMB-07, AMB-17 |
| W9 No audit trail | Append-only audit log of changes to important records, with actor and time; actors are staff users, with a system actor for the legacy import. | `audit_log`, `staff_user` | FR-13, HR-05, HR-08, DR-13; AMB-13 |
| Identification by name (DQ-06d) | Surrogate keys for every person; names stored as recorded. | all person tables | AMB-09, AMB-25 |
| Group sessions | Per-student participation with capacity enforced under concurrency. | `session_participant`, `tutoring_session.max_participants` | FR-10, FR-11, GR-01..07, DR-09, DR-10; AMB-15, AMB-30 |
| Time handling | Store moments as `timestamptz`, business dates as `date`; report in Africa/Accra. | all time columns | HR-10, RR-06; AMB-14 |

**No inconsistency with the approved model was found.** Every finding in §4 is already covered by a requirement or ambiguity entry in MODEL.md, and the raw-data answers agree with MODEL.md §6.5 once AMB-02 is taken into account (Q1: Adjei 14 raw vs 13 after AMB-02; Q3, Q4 and Q5 identical). MODEL.md and the ERDs were not modified.

---

## 9. Assumptions and open points

| ID | Assumption or open point | Effect | Where resolved |
|---|---|---|---|
| A-1 | Export date-times are local time, Africa/Accra (UTC+0); "February" = `[2025-02-01, 2025-03-01)` local; a session's date is its local calendar date. | All period filters and rate lookups | MODEL.md §6.8, AMB-14 (approved) |
| A-2 | For the 5 students with no logged rate change, the rate shown in `sessions.csv` ("current") applied for all of February. | 20 of 33 completed sessions in Q2 | AMB-03 (opening rates; awaiting confirmation) |
| A-3 | A logged rate change takes effect for the whole of its `effective_from` day. | Q2, Q4, Q5 | MODEL.md AMB-04 / §6.8 |
| A-4 | A rescheduled row is the same session as the row whose slot it replaced, matched on student, tutor, subject and `rescheduled_from = scheduled_for`. | Q4, DQ-08 | AMB-20 |
| A-5 | `RESCHEDULED` is not a missed session; `CANCELLED` counts as missed regardless of who cancelled. | Q3 | AMB-06 and AMB-07 (who cancelled), both adopted and awaiting the manager's confirmation |
| A-6 | "Delivered" = `COMPLETED`; no-shows are not revenue. | Q1, Q2 | AMB-17, AMB-18 |
| A-7 | Charge = hourly rate × minutes / 60. | Q2, Q4 | AMB-19 |
| A-8 | The DQ-09c subject/topic check is a keyword heuristic for human review, not proof. | DQ-09c | — |
| O-1 | Which of sessions 39 and 40 really happened; the lower ID is weak evidence because IDs are not in booking order (DQ-12a). | Q1, Q2 | AMB-02 (awaiting confirmation) |
| O-2 | Which of the 5 unlisted tutor–subject pairs are real qualifications. | Q2 subject split | AMB-01 / AMB-28 (manager) |
| O-3 | Results were produced on PostgreSQL 18.7, not the README's PostgreSQL 17 in Docker (Docker is not installed here). The scripts use no PostgreSQL 18 features. Re-running the three scripts on PostgreSQL 17 is recommended before the review. | Environment | — |

---

## 10. Commands executed and outcomes

All commands were run on Windows from the repository root unless stated. Output files are in `investigation/results/`.

| # | Command | Outcome |
|---|---|---|
| 1 | `git fetch origin`; `git checkout main`; `git merge --ff-only origin/main`; `git checkout -b feature/existing-system-assessment` | `main` fast-forwarded to `0770d51` (merge of PR #1, the approved model). New branch created from it. Working tree was clean. |
| 2 | `sha1sum data/*.csv` | `9123425011ee…` (rate_changes), `0bffc1f29713…` (sessions), `7c3bbb70b117…` (tutors) — unchanged from the start of the project. Re-checked after the investigation: unchanged. |
| 3 | `docker --version` | Not found (also not found inside WSL Ubuntu). |
| 4 | `initdb -D <scratch>\pg\data -U postgres --auth=trust --encoding=UTF8 --locale=C -c listen_addresses=127.0.0.1 -c port=55432` (PostgreSQL 18.7 binaries) | Scratch cluster created outside the repository. |
| 5 | `pg_ctl -D <scratch>\pg\data -l <scratch>\pg\server.log start` | Server started: `listening on IPv4 address "127.0.0.1", port 55432`; `select version()` → `PostgreSQL 18.7 on x86_64-windows`. |
| 6 | `psql -h 127.0.0.1 -p 55432 -U postgres -d postgres -X -v ON_ERROR_STOP=1 -f investigation/sql/load_raw_csv.sql` | Exit 0. `COPY 41`, `COPY 2`, `COPY 4`. |
| 7 | `psql … -f investigation/sql/data_quality_checks.sql` | First run: stopped at DQ-07a (`column "no_show" does not exist` — an output alias used inside an `ORDER BY` expression). Fixed the query; re-run: exit 0. |
| 8 | `psql … -f investigation/sql/business_questions.sql` | Exit 0. The Q4 summary first contained a typed-in reschedule count; it was replaced with a value computed from the chain and re-run. |
| 9 | Steps 6–8 re-run in order from an empty schema | All three exit 0; 0 `ERROR` lines. Outputs saved to `investigation/results/*.out.txt`. |

**Later change.** The three scripts were afterwards rewritten as plain SQL so they run in pgAdmin. The psql-only `\echo` and `\pset` lines were removed, and the section titles became comments. `load_raw_csv.sql` keeps its three `\copy` lines, because loading the CSVs needs them; in pgAdmin, use its import tool for that step instead. The queries themselves did not change. A fresh copy of the data, loaded the same way pgAdmin's import loads it, gave output identical to the saved `*.out.txt` files. The `.out.txt` files are the original psql runs, which is why they still show `===` section headings and `COPY` lines.

The scratch cluster lives in a temporary folder outside the repository and can be stopped with `pg_ctl -D <scratch>\pg\data stop`.

To reproduce in psql, started from the project folder (the CSV paths are relative to it):

1. `\i investigation/sql/load_raw_csv.sql` creates `raw_brightpath` and loads the three CSVs with `\copy`.
2. `\i investigation/sql/data_quality_checks.sql` and `\i investigation/sql/business_questions.sql` run the queries.

---

## 11. Files

| File | Status | Purpose |
|---|---|---|
| `docs/EXISTING_SYSTEM_ASSESSMENT.md` | New | This report |
| `investigation/sql/load_raw_csv.sql` | New | Creates `raw_brightpath` for loading the CSVs unchanged |
| `investigation/sql/data_quality_checks.sql` | New | DQ-00 to DQ-12 |
| `investigation/sql/business_questions.sql` | New | Q1–Q5 |
| `investigation/results/load_raw_csv.out.txt` | New | Executed output of the load |
| `investigation/results/data_quality_checks.out.txt` | New | Executed output of the checks |
| `investigation/results/business_questions.out.txt` | New | Executed output of Q1–Q5 |
| `data/*.csv`, `MODEL.md`, `docs/erd/*` | Unchanged | — |
