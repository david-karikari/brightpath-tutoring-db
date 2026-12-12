# Bright Path Tutoring Centre — Business Question Results

The queries are in [`sql/business_questions.sql`](../sql/business_questions.sql), labelled **Q1–Q5**. The verification checks **V1–V8** are in [`sql/tests/validate_business_questions.sql`](../sql/tests/validate_business_questions.sql). Every result below is copied from running these files against the production database.

| Item | Value |
|---|---|
| Database | `brightpath_tutoring`, schema `brightpath`, PostgreSQL 18.7 (the SQL uses nothing newer than PostgreSQL 17) |
| Data | The migrated legacy export ([SEED_DATA.md](SEED_DATA.md)), checked before running: 4 tutors, 4 subjects, 7 students, 9 rates, 38 sessions, 38 participations, 2 reschedules |
| Period | February 2025, Accra local time: `scheduled_start >= '2025-02-01 00:00 Africa/Accra'` and `< '2025-03-01 00:00 Africa/Accra'`. The half-open range includes all of 28 February. |
| How to run | `\i sql/business_questions.sql` from psql in the project folder |

**Verified** means checked by an executed query. **Assumption** means a rule from MODEL.md that the business has not yet confirmed.

## Q1 — How many sessions did each tutor deliver last month?

**Query:** `Q1` in `sql/business_questions.sql`.

| tutor | sessions_delivered |
|---|---|
| Mr Adjei | 13 |
| Mr Tetteh | 12 |
| Ms Bonsu | 7 |
| Ms Owusu | 0 |

**In plain English:** Mr Adjei delivered the most sessions in February (13). Ms Owusu delivered none, but still appears, as the question requires.

**Rules applied:**
- **Delivered session:** a `HELD` session with at least one `ATTENDED` student (MODEL.md glossary, AMB-17).
- **Tutors with no sessions:** the query starts from `tutor` with a `LEFT JOIN`, so tutors with no sessions show 0.
- **Counting:** sessions are counted, not students. The query tests for an attended student with `EXISTS` instead of joining participants. A group session with three students therefore counts once.

**Verified:**
- 13 + 12 + 7 = 32, which equals the 32 held sessions with an attended student (V1).
- 0 sessions fall outside February. The first session is 3 February and the last is 27 February (V2).
- **Group sessions:** there are none in the data, so I tested the rule in a transaction I rolled back. I added a 28 February group session for Ms Owusu with two attended students and one no-show. Her count became 1, not 2, and the 28 February session was included.

**Limitations:**
- **Session 40 (AMB-02).** Mr Adjei's count is 13 because the double-booked session 40 was not migrated. If the manager confirms that both sessions took place, his count is 14.
- **No-shows (AMB-17).** The 4 held sessions where the student did not attend are not counted as delivered (V3). If a one-to-one no-show should count for the tutor, Ms Bonsu gets +3 and Mr Adjei +1.

## Q2 — Which subjects bring in the most revenue?

**Query:** `Q2` in `sql/business_questions.sql`.

| subject | billed_participations | revenue_ghs |
|---|---|---|
| English | 11 | 700.00 |
| Science | 9 | 620.00 |
| French | 7 | 440.00 |
| Maths | 5 | 340.00 |
| **Total** | **32** | **2,100.00** |

**In plain English:** English brought in the most revenue in February (GHS 700), and Maths the least (GHS 340).

**Rules applied:**
- **What is billed:** only students marked `ATTENDED` in `HELD` sessions. No-shows and cancellations bring no revenue (AMB-18).
- **Charge per student:** `applied_hourly_rate_ghs × duration_minutes / 60`, rounded to 2 decimal places (AMB-19).
- **Which rate:** `applied_hourly_rate_ghs` is the rate in force on the session's Accra date. The database records it when the student is marked attended (HR-09, AMB-04). It is never the student's current rate.
- **Group sessions:** each attended student is charged at their own rate, and the charges are added up (AMB-15). The rolled-back group test above added 120.00 + 105.00 = 225.00 to French: 90 minutes at Selorm's GHS 80 plus 90 minutes at Kojo's GHS 70.
- **Subjects with no revenue:** the query starts from `subject` with a `LEFT JOIN`, so a subject with no revenue would show 0.00. All four subjects earned revenue in February.

**Verified:**
- The 32 billed participations equal the 32 attended participations (V1).
- 0 attended participations are missing a billed rate, and 0 were billed at a rate other than the one in force on the session date (V4).
- Using today's rates would give GHS 2,150 instead of 2,100 (V5). The GHS 50 difference is the five pre-15-February sessions:
  - Kojo: 2 sessions billed at 60, not 70;
  - Abena: 3 sessions billed at 50, not 60.

**Limitations:**
- **Assumed opening rates (AMB-03).** Every student's rate before their first logged change is assumed to start on 2025-02-01. For the five students with no logged change, that rate is the export's "current" rate.
- **Session 40 (AMB-02).** Maths would be GHS 70 higher if session 40 is reinstated.
- **Unverified qualifications (AMB-01).** English (GHS 700) includes sessions on tutor–subject pairs that are UNVERIFIED.
- **Comparison with the assessment.** The assessment's CSV figure for Maths was 410. The difference of 70 is session 40.

## Q3 — Which students are slipping on attendance?

**Query:** `Q3` in `sql/business_questions.sql`. It returns only the students who are slipping, with the counts that make them qualify.

| student | missed | no-shows | withdrawals | cancellations | Feb bookings | reschedules (not counted) |
|---|---|---|---|---|---|---|
| Selorm Agbeko | **4** | 2 | 0 | 2 | 9 | 0 |

**Evidence:** `Q3 evidence`, the next query in the same file, lists every February booking that was missed or rescheduled, for every student, with its date, subject, tutor, outcome and who cancelled. Its `counted_as_missed` column marks the rows behind the totals above.

| student | slot | subject | tutor | outcome | cancelled_by | counted_as_missed |
|---|---|---|---|---|---|---|
| Abena Osei | 2025-02-12 18:00 | Science | Mr Tetteh | RESCHEDULED to 2025-02-13 18:00 | | false |
| Abena Osei | 2025-02-13 18:00 | Science | Mr Tetteh | RESCHEDULED to 2025-02-19 18:00 | | false |
| Abena Osei | 2025-02-19 17:00 | French | Mr Adjei | NO_SHOW | | true |
| Kojo Mensah | 2025-02-20 16:00 | Science | Ms Bonsu | NO_SHOW | | true |
| Selorm Agbeko | 2025-02-04 14:00 | English | Ms Bonsu | NO_SHOW | | true |
| Selorm Agbeko | 2025-02-11 14:00 | English | Ms Bonsu | CANCELLED | UNKNOWN | true |
| Selorm Agbeko | 2025-02-11 17:00 | French | Mr Tetteh | CANCELLED | UNKNOWN | true |
| Selorm Agbeko | 2025-02-18 14:00 | English | Ms Bonsu | NO_SHOW | | true |

Abena and Kojo each missed one session, below the threshold. Every other student attended all their February bookings.

**In plain English:** only Selorm Agbeko is slipping. He missed 4 of his 9 February sessions: 2 no-shows and 2 cancellations whose initiator was not recorded.

**Rules applied:**
- **Threshold:** two or more missed sessions in February (RR-03).
- **Missed:** a no-show, a withdrawal, or a cancelled session (MODEL.md glossary, AMB-07). The `missed` column uses this rule, which is adopted and awaits the manager's confirmation (terms: MODEL.md §17.1).
- **Reschedules:** shown in the evidence query, but not counted as missed, because the session still took place (AMB-06). Abena has one missed session (a no-show), so she is not listed; counting her two reschedules would give her 3.
- **Who cancelled:** the evidence query shows `cancelled_by` for each cancellation (student/family, tutor/centre or unknown), so the result can be recounted if cancellations the student did not initiate are excluded.

**Verified:**
- The bookings per student add up to 38, the total number of participations (V1).
- Selorm is flagged under either rule: 4 counting all cancellations, and 2 counting only family cancellations (his two no-shows; both cancellations are `UNKNOWN`).
- Same definitions and result as before the query was shortened (rubric finding L3): the earlier 12-column version gave Selorm 9 bookings, 2 no-shows, 2 cancellations and 4 missed, and flagged no one else.

**Limitations:**
- **Who cancelled is unknown.** Both legacy cancellations (sessions 15 and 34) have party `UNKNOWN`, because the export does not record it. Counting them against Selorm is the adopted interim rule (AMB-07). It overstates his absences if the tutor or centre cancelled. Under the family-only rule he would still be flagged, at exactly the threshold.

## Q4 — A session's full history, for a disputed bill

**Query:** `Q4` in `sql/business_questions.sql`. **Inputs:** the student, subject and local date are set once, in the `inputs` block at the top of the query (`'Abena Osei'`, `'Science'`, `DATE '2025-02-19'`). Change them there to look up another session. The name must match exactly one student: if two students share it, the query stops with "more than one row returned by a subquery" instead of mixing their records (checked with a second Abena Osei in a rolled-back transaction). The values are plain SQL literals typed by whoever runs the query, so it works the same in psql and pgAdmin; an application would bind them as parameters instead (as the DAOs do).

| step | event | moved_from | slot | duration_minutes | requested_by | reason | recorded_by | rate_in_force_ghs | rate_effective_from | session_status | billed_rate_ghs | charge_ghs |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 0 | Originally booked | | 2025-02-12 18:00 | 60 | | | | 50.00 | 2025-02-01 | | | |
| 1 | Rescheduled | 2025-02-12 18:00 | 2025-02-13 18:00 | 60 | not recorded | not recorded | not recorded (legacy import) | 50.00 | 2025-02-01 | | | |
| 2 | Rescheduled | 2025-02-13 18:00 | 2025-02-19 18:00 | 60 | not recorded | not recorded | not recorded (legacy import) | 60.00 | 2025-02-15 | | | |
| 3 | Took place | | 2025-02-19 18:00 | 60 | | | | 60.00 | 2025-02-15 | HELD / ATTENDED | 60.00 | 60.00 |

**In plain English:**
- The session was first booked for 12 February at 18:00.
- It was moved to 13 February, then to 19 February, and took place then.
- Her rate was GHS 50 on the original date (12 February) and on 13 February. It rose to GHS 60 on 15 February.
- Abena was charged GHS 60 for the hour. That was her rate on 19 February, the day the session took place.

**Rules applied:**
- **Which session:** the `HELD` Science session that Abena attended on the local date 2025-02-19.
- **Original slot:** the `previous_start` of reschedule number 1.
- **Moves:** each reschedule is listed in `sequence_no` order.
- **Rate in force:** for each slot in the history, the rate with the latest `effective_from` on or before that slot's Accra date, so the dispute can see what each date would have cost.
- **Charge:** comes from the rate recorded on her participation, at the rate on the day the session took place (AMB-04).

**Verified:**
- The two moves link up exactly: each move starts where the previous one ended, and the final slot is the session's current time.
- The billed rate (record effective 2025-02-15, GHS 60) is the rate in force on 19 February (V4).

**Missing details, shown as missing, not invented:**
- Who asked for each move, why, and when it happened are not in the export. They show as "not recorded".
- The moves were recorded by the legacy import, not by a member of staff.
- The export does not record when the original booking was made.

**Awaiting the manager's confirmation:** charging the rate in force on the day the session took place is the adopted rule (AMB-04). If the rate on the original booking date applies instead, the charge is GHS 50, which the query now shows in the `rate_in_force_ghs` column of step 0.

## Q5 — What was a student's rate on a given date?

**Query:** `Q5` in `sql/business_questions.sql`. **Inputs:** the student and date, in the `inputs` block at the top (`'Kojo Mensah'`, `DATE '2025-02-10'`). Checked with other inputs: Kojo on 2025-02-15 gives GHS 70; Abena on 2025-02-14 gives GHS 50; an unknown name gives no rows; a name shared by two students stops the query with "more than one row returned by a subquery" (checked with a second Kojo Mensah in a rolled-back transaction).

| student | on_date | hourly_rate_ghs | in_force_from | change_reason | next_change_from | next_rate_ghs |
|---|---|---|---|---|---|---|
| Kojo Mensah | 2025-02-10 | 60.00 | 2025-02-01 | Opening rate at legacy import; effective date 2025-02-01 assumed (AMB-03) | 2025-02-15 | 70.00 |

**In plain English:** Kojo Mensah's rate on 10 February 2025 was GHS 60 an hour. It rose to GHS 70 on 15 February.

**Rule applied:**
- The rate in force on a date is the record with the latest `effective_from` on or before that date.
- The query orders Kojo's rates by date and keeps the one whose period contains 10 February: from 2025-02-01, until the next change on 2025-02-15.

**Why the later change does not affect the answer:** the GHS 70 rate starts on 15 February, which is after 10 February. Rate records are never overwritten. A change adds a new record with its own start date, so the earlier rate stays in the history. The export's rate column shows 70 for every Kojo session because it holds his current rate, which is why the export cannot answer this question and the rate history can.

**Assumption:** the 2025-02-01 start date of the GHS 60 rate is assumed (AMB-03). The GHS 60 amount itself comes from the logged change (`old_rate` 60 → `new_rate` 70).

## Verification checks (V1–V8)

Run with `psql -h localhost -U postgres -d brightpath_tutoring -f sql/tests/validate_business_questions.sql`.

| Check | What it tests | Result |
|---|---|---|
| V1 | February sessions by status and attendance, counting each session once | CANCELLED/BOOKED 2, HELD/ATTENDED 32, HELD/NO_SHOW 4. Sessions = participations in every group, so nothing is counted twice. |
| V2 | Sessions outside February | 0. The first session is 2025-02-03 16:00 and the last is 2025-02-27 17:00. |
| V3 | Held sessions with no participants / with no attended participant | 0 / 4. The 4 are the one-to-one no-shows, correctly left out of Q1. |
| V4 | Attended participations with no billed rate / with a rate other than the one in force | 0 / 0 |
| V5 | February revenue at the billed rate vs at the current rate | 2,100.00 vs 2,150.00, showing that the historical rate is used |
| V6 | `monthly_tutor_summary` sessions delivered vs the Q1 rule, February (full join, so a missing tutor also fails) | 0 tutors disagree: **PASS** |
| V7 | `monthly_tutor_summary` February revenue vs Q2's total, and one row per tutor | 2,100.00 and 2,100.00; 4 tutor rows: **PASS** |
| V8 | `monthly_tutor_summary` February hours, cancellations, still-scheduled sessions and no-shows vs counts taken straight from the sessions | 32.00 h, 2, 0, 4 on both sides: **PASS** |

**Also checked, outside the file:** a group session added and rolled back inside a transaction. It counted once in Q1, was billed per student in Q2, and was included on 28 February.

## Business-rule decisions awaiting the manager's confirmation

| Decision | Current rule | Effect if the answer differs |
|---|---|---|
| AMB-02: session 39 or 40 | 39 kept | Q1 Adjei 14; Q2 Maths +70 |
| AMB-17: is a no-show a delivered session? | No | Q1 Bonsu +3, Adjei +1 |
| AMB-18: are no-shows billed? | No | Q2 revenue rises |
| AMB-04: rate for a rescheduled session | Rate on the day it took place | Q4 charge would be GHS 50 |
| AMB-07: which cancellations count against a student | All | Leave out the `UNKNOWN` cancellations in `Q3 evidence`; Selorm is still flagged (2) |
| AMB-06: do reschedules count as missed? | No | Abena would reach 3 and be flagged |
| AMB-03: opening rate start date | 2025-02-01 | Q2 and Q5 change if earlier rates existed |
| AMB-15: group pricing | Each student pays their own rate | Q2 group revenue would change |

## Blockers and defects

None. Every query ran against the production database. No schema or seed changes were needed, and no data was changed.
