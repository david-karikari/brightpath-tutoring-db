# Bright Path Tutoring Centre — Data Model (Draft for Review)

> **Dates.** Revision dates are the real dates the work was done and match the Git history. The business scenario has its own date: "today" is 2025-02-28 and "last month" is February 2025 (§1), which is what every query and report uses.
>
> **Status (revision 5, 2026-12-12; the revision log is in §16).** Sections 1–16 are the model as committed before the schema, kept as written so the review can see what was decided up front (revision 4 redraws one part of the conceptual ERD; §17.2 row 10). Section 17 records where the built database differs from this draft or settles what the draft left open, and defines the approval terms used in all documents.

**Source tags used throughout**

| Tag | Meaning |
|---|---|
| **E** | Explicit — stated in the lab brief or `BUSINESS_QUESTIONS.md` |
| **D** | Evidenced by the supplied sample data (`data/*.csv`) |
| **A** | Engineering assumption — needs reviewer confirmation where marked in the ambiguity log |
| **RV** | Reviewer-directed — decided at the modelling check-in (revision 2) |

---

## 1. Project overview

Bright Path Tutoring Centre arranges one-to-one tutoring and is about to add group sessions (E). Records are kept today as spreadsheet exports (`sessions.csv`, `rate_changes.csv`, `tutors.csv`) that repeat data, overwrite history and allow a tutor to be double-booked (E, D).

The centre needs a database that:

- answers five business questions (tutor activity, revenue by subject, attendance, a disputed session's history, a student's rate on a date) (E);
- makes double-booking a tutor **impossible at the database level** (E);
- reconstructs any session's full history, including reschedules and the rate that applied at the time (E);
- records who changed a rate or a session, and when (E);
- takes on group sessions without a rebuild (E).

"Today" is **2025-02-28**; "last month" is **February 2025** (E).

## 2. Modelling objectives

1. **One fact, one place.** Remove the repetition in the exports (student and guardian details on every row; a multi-valued subjects field) — target 3NF.
2. **History is data, not an overwrite.** Rates and reschedules are stored as records with dates, never replaced in place.
3. **Rules live in the database.** The double-booking rule and other "must never happen" rules are expressed as constraints, not application conventions.
4. **Group-ready from day one.** Separate the *session* (a tutor's time slot) from the *participation* of each student in it, so one-to-one is simply a session with one participant.
5. **Accountability.** Every change to a rate or a session is attributable to a known actor and a time.
6. **No speculative design.** Model only what the brief, the questions or the data justify; everything else goes in the ambiguity log.

## 3. Requirements

### 3.1 Functional requirements

| ID | Requirement | Source |
|---|---|---|
| FR-01 | Register a student and link them to the guardian(s) responsible for them, with contact details. | E (billed to the family), D |
| FR-02 | Register a tutor and the subjects they are qualified to teach. | E, D |
| FR-03 | Maintain a catalogue of subjects. | D |
| FR-04 | Book a one-to-one session: tutor, subject, student, start time, duration. | E |
| FR-05 | Reschedule a session while keeping its identity. | E (reschedules); identity = A (AMB-20) |
| FR-06 | Cancel a session, recording who cancelled, when, and on whose behalf. | E (cancellations); detail = A (AMB-07) |
| FR-07 | Record each student's attendance outcome (attended / no-show). | E (Q3) |
| FR-08 | Change a student's hourly rate from a stated effective date, without losing the old rate. | E |
| FR-09 | Record free-form progress notes written by tutors after a session. | E |
| FR-10 | Book a group session: one tutor, several students, one slot. | E (coming change) |
| FR-11 | Withdraw one student from a group session without cancelling it for the others. | A |
| FR-12 | Retire students, tutors and guardians who have history, instead of deleting them. | A (AMB-16) |
| FR-13 | Identify the staff member who performs each change. | E ("who changed it") |

### 3.2 Data integrity requirements

| ID | Requirement | Source |
|---|---|---|
| DR-01 | A tutor can never be in two sessions whose time slots overlap, unless one is cancelled. | E |
| DR-02 | Back-to-back sessions are allowed: a session ending at 16:00 does not clash with one starting at 16:00. | A, D (six back-to-back pairs) (AMB-12) |
| DR-03 | A cancelled session frees its slot; a rescheduled session frees its old slot. | A (AMB-11) |
| DR-04 | A student has exactly one rate in force on any date — never two: `UNIQUE (student_id, effective_from)`. | E (implied by Q5), RV (finding 6) |
| DR-05 | Rates are positive amounts in Ghana cedis (GHS). | D, A |
| DR-06 | Session durations are positive whole minutes. | D, A |
| DR-07 | Statuses, attendance outcomes and responsible parties come from fixed vocabularies. | A |
| DR-08 | Every session's (tutor, subject) pair must exist as a recorded qualification in `tutor_subject`. | A (AMB-01), RV (finding 2) |
| DR-09 | A session has at most `max_participants` non-withdrawn students, even when students are added concurrently; a one-to-one session has exactly one. | E (one-to-one), A (capacity, AMB-30), RV (finding 4) |
| DR-10 | A student appears at most once in a given session. | A |
| DR-11 | Cancellation details are present if and only if a session is cancelled. | A |
| DR-12 | Records that history depends on (students, tutors, sessions, rates, reschedules) cannot be deleted while that history exists. | E (history), A |
| DR-13 | Audit entries can never be changed or removed. | A |
| DR-14 | Subject names are unique; guardian emails are unique regardless of letter case. | D (`TETTEH.G@` vs `tetteh.g@`), A |
| DR-15 | Attendance outcomes are recorded only for sessions that were held; progress notes only for students who attended. | A |
| DR-16 | The rate record applied to a participation belongs to that participation's student. | RV (finding 1) |
| DR-17 | A **new** booking requires a `CONFIRMED` qualification for its tutor and subject; existing sessions may reference `UNVERIFIED` ones. | RV (finding 2), A (AMB-28) |
| DR-18 | The applied-rate fields of a participation are present if and only if it is `ATTENDED`. | RV (finding 1), A (AMB-18) |
| DR-19 | A progress note can only exist for a student who participates in the note's session. | RV (finding 3) |

### 3.3 Historical and audit requirements

| ID | Requirement | Source |
|---|---|---|
| HR-01 | Every rate a student has ever had is kept with its effective date. | E |
| HR-02 | The rate in force for any student on any date can be determined. | E (Q5) |
| HR-03 | A session's original booked time and every reschedule (from-slot, to-slot, who, when, why) are kept. | E (Q4) |
| HR-04 | A session's full history, and the rate charged for it, can be reconstructed for a disputed bill. | E (Q4) |
| HR-05 | Who changed a rate or a session, and when, is recorded. | E |
| HR-06 | The date a rate *takes effect* is kept separately from the time it was *recorded*. | A |
| HR-07 | Cancellations and no-shows are kept as records, never deleted. | E (Q3) |
| HR-08 | Changes to other important records (participation, guardian links, qualifications) are also audited. | A (AMB-13) |
| HR-09 | The rate actually billed for each attended participation is recorded when it becomes billable and is never changed by later corrections to rate history. | RV (finding 1) |
| HR-10 | Every moment in time is stored unambiguously (with time zone); business dates are stored as calendar dates. | RV (finding 5), A (AMB-14) |

### 3.4 Reporting requirements

| ID | Requirement | Source |
|---|---|---|
| RR-01 | Q1 — completed sessions per tutor in February 2025, **including tutors with none** (Ms Owusu). | E |
| RR-02 | Q2 — revenue by subject for completed sessions in February 2025, at the rate in force on each session's day. | E |
| RR-03 | Q3 — students with two or more cancelled or no-show sessions in February 2025. | E |
| RR-04 | Q4 — Abena Osei's Science session held on 2025-02-19: every reschedule and the rate charged. | E |
| RR-05 | Q5 — a student's rate on a given date (e.g. Kojo Mensah on 2025-02-10). | E |
| RR-06 | Reporting periods ("February", "the day of the session") are evaluated in the centre's local time (Africa/Accra). | A (AMB-14) |

### 3.5 Future (group-session) requirements

| ID | Requirement | Source |
|---|---|---|
| GR-01 | Group sessions are added without redesigning existing tables. | E |
| GR-02 | Attendance is recorded per student within a group. | E (implied) |
| GR-03 | Each student in a group can be billed individually. | A (AMB-15) |
| GR-04 | A whole session can be cancelled, or one student can withdraw. | A |
| GR-05 | DR-01 still holds: a tutor cannot run two overlapping sessions of any kind. | E |
| GR-06 | Each session has a participant capacity. | A |
| GR-07 | Group pricing can be introduced later without restructuring. | A (pricing not given) |

---

## 4. Conceptual model

### 4.1 Entities kept

| Entity | Business purpose | Key attributes (conceptual) | Why a separate entity |
|---|---|---|---|
| **Student** | A learner who takes sessions and is charged for them. | name, active/retired | Repeated on every session row today (D); rates, attendance and notes attach to it. |
| **Guardian** | The family contact responsible for a student and the bill. | name, phone, email | Contact details repeat per session (D) and must be maintained in one place; may be shared by siblings (AMB-08). |
| **Tutor** | A person who delivers sessions. | name, active/retired | Must exist with no sessions (Ms Owusu, Q1) (D, E). |
| **Subject** | What is taught. | name | Revenue is grouped by it (Q2); packed into a list in `tutors.csv` today (D). |
| **Tutor qualification** (TutorSubject) | Which subjects a tutor may teach. | status (confirmed / unverified), who confirmed it and when | A genuine many-to-many (D: four tutors × two subjects each). |
| **Session** | One tutor, one subject, one time slot. The unit the double-booking rule protects. | start, duration, status, capacity, cancellation details | The slot belongs to the tutor, not to any student — this is what lets groups work. |
| **Session participation** (SessionParticipant) | A student's place in a session and their individual outcome. | attendance outcome, withdrawal details, the rate it was billed at | Attendance and billing are per student (Q3, GR-02/03). |
| **Student rate** (RateHistory) | The hourly rate a student pays from an effective date. | amount, effective from, authorized by, recorded when | The export overwrites rates (E, D); Q2/Q4/Q5 need history. |
| **Reschedule** (SessionRescheduleHistory) | One move of a session from one slot to another. | order, from-slot, to-slot, requested by, reason, performed by, recorded when | Q4 asks for every reschedule (E); today they are separate rows linked by timestamp (D). |
| **Progress note** | A tutor's free-form note about one student in one session. | text, recorded by, recorded when | Optional, variable in shape and length (E); must not bloat participation. |
| **Staff user** (StaffUser) | Anyone who changes records — manager, administrator, tutor, or the import process. | username, name, role | "Who changed it" needs a real actor (E); the rate log only says "Centre manager" (D). |
| **Audit entry** (AuditLog) | An immutable record of a change to an important record. | what changed, action, before/after, who, when | HR-05/HR-08; independent of business tables so it survives any later change. |

### 4.2 Candidates rejected or merged

| Candidate | Decision | Reason |
|---|---|---|
| SessionStatusHistory | **Rejected (for now).** | Session status has only two possible transitions (Scheduled → Held, Scheduled → Cancelled). Cancellation who/when/why is stored on the session and every change is in the audit log. Revisit if the lifecycle grows. |
| Separate "current rate" on Student | **Rejected.** | Would duplicate the latest Student rate and go stale — the exact failure in `sessions.csv`. The current rate is the latest one in force. |
| Person supertype (shared by student, guardian, tutor) | **Rejected.** | No shared behaviour is required; adds joins without answering any question. See AMB-09. |
| Enrollment (student in subject or programme) | **Not modelled.** | The brief says students "enroll" but no data or question uses an enrollment; a booking implies it. Logged as AMB-27. |
| Invoice / bill | **Not modelled.** | Billing is "to the family" but no invoice data or question exists. The rate billed is recorded on each attended participation (AMB-24); an invoice entity can be added later. |

### 4.3 Relationships (cardinality and participation)

| # | Relationship | Cardinality | Participation | Notes |
|---|---|---|---|---|
| R1 | Guardian **is responsible for** Student | M:N | Student: at least one guardian (business, not DB-enforced). Guardian: at least one student. | Siblings can share a guardian; a student can have two guardians (AMB-08). |
| R2 | Tutor **is qualified to teach** Subject | M:N | Both optional: a new tutor or new subject may have none yet. | D: each tutor lists two subjects; each subject has two tutors. |
| R3 | Tutor **delivers** Session | 1:N | Session: exactly one tutor (mandatory). Tutor: zero or more (Ms Owusu has zero). | |
| R4 | Subject **is taught in** Session | 1:N | Session: exactly one subject. | A group session teaches one subject. |
| R5 | Session **includes** Student (via Session participation) | M:N | Participation: exactly one session and one student. Session: 0..`max_participants` (exactly 1 for one-to-one). Student: zero or more. | Associative entity carries per-student attendance. |
| R6 | Student **is charged at** Student rate | 1:N | Rate: exactly one student. Student: one or more before they can be billed. | Effective-dated history. |
| R7 | Session **is moved by** Reschedule | 1:N | Reschedule: exactly one session. Session: zero or more. | Rescheduling **keeps the session's identity** (AMB-20). |
| R8 | Session participation **is described by** Progress note | 1:N | Note: exactly one participation. Participation: zero or more notes. | Per student, so it works for groups. |
| R9 | Staff user **acts as** Tutor | 1:1, optional both sides | A tutor may have a login; non-tutor staff do not have a tutor record. | Lets a tutor's own changes be attributed. |
| R10 | Staff user **authorizes** Student rate / **performs** Reschedule / **cancels** Session / **records** Progress note / **confirms** Tutor qualification | 1:N each | The child always has exactly one actor (cancellation and confirmation: only when they apply). | "Confirms" attaches to the Tutor–Subject relationship, so it is drawn in the logical ERD only. |
| R11 | Staff user **makes** Audit entry | 1:N | Audit entry: exactly one actor. | |
| R12 | Student rate **is applied to** Session participation | 1:N | Participation: zero or one applied rate (one exactly when attended). Rate: zero or more participations. | The rate billed, fixed when billed (HR-09). |

**The specific questions from the brief, answered:**

- *Can guardians be shared?* Yes — M:N (AMB-08).
- *Can a student have multiple guardians?* Yes — M:N, with one marked as primary contact.
- *Can a tutor teach multiple subjects / a subject have multiple tutors?* Yes — M:N via Tutor qualification (D).
- *Can a session have multiple students?* Yes — via Session participation; one-to-one is a session with capacity 1.
- *Can a student take part in many sessions?* Yes.
- *Does attendance belong to the session or the participant?* **The participant.** The session holds only whether it ran or was cancelled; each student's attended / no-show / withdrawn outcome is on their participation.
- *Does rescheduling create a new session?* **No.** The session keeps its identity; its current slot is updated and the move is recorded as a Reschedule. The three export rows 36 → 37 → 38 become **one** session with two reschedules.

### 4.4 Business glossary

| Term | Meaning in this model |
|---|---|
| **Slot** | The half-open time interval `[start, start + duration)`. |
| **Active session** | A session whose status is Scheduled or Held. Only active sessions occupy a tutor's slot. |
| **Held** | The session ran (the tutor was there and the slot was used). |
| **Completed / delivered session** | A Held session in which at least one student attended. This is what Q1 counts. |
| **Missed (attendance failure)** | For a student: a no-show, a withdrawal, or a cancellation of their session (Q3; see AMB-06, AMB-07). |

---

## 5. Conceptual ERD

![Conceptual ERD — Bright Path Tutoring Centre](docs/erd/conceptual-erd.svg)

*Source:* [`docs/erd/conceptual-erd.svg`](docs/erd/conceptual-erd.svg) — an editable draw.io diagram (open it in draw.io / diagrams.net to change it).

*Reading the notation (crow's foot):* a double bar means exactly one, a bar with a circle means zero or one, a crow's foot with a bar means one or more, and a crow's foot with a circle means zero or more. Example: TUTOR — SESSION ("delivers") — a session has exactly one tutor; a tutor delivers zero or more sessions. Audit entries describe changes to any important record; those links are deliberately not drawn as relationships (see §10).

Revision 2 adds STUDENT_RATE **is applied to** SESSION_PARTICIPATION (R12). Staff confirmation of a qualification (R10) belongs to the Tutor–Subject relationship itself, so it appears only in the logical ERD, on `tutor_subject`.

Revision 4 draws the tutor qualification as the associative entity TUTOR_QUALIFICATION in place of the TUTOR–SUBJECT line (§17.2 row 10). The diagram as first committed is in the history of `docs/erd/conceptual-erd.svg`.

---

## 6. Logical model

### 6.1 Naming conventions

- Tables: `snake_case`, singular (`student`, `session_participant`).
- Surrogate primary key: `<table>_id`. Foreign key columns reuse the referenced key's name (`student_id`), except actor references to `staff_user`, which are named for their role (`authorized_by`, `cancelled_by`, `rescheduled_by`, `recorded_by`, `changed_by`).
- The session table is `tutoring_session`, not `session`, so it is never confused with a database or JDBC session, or with SQL's `SESSION_USER`.
- Money columns carry the currency: `hourly_rate_ghs`. Durations carry the unit: `duration_minutes`.
- Coded values are uppercase words (`HELD`, `NO_SHOW`).

### 6.2 Relations

Key: **PK** primary key · **CK** candidate (alternate) key · **FK** foreign key · **H** holds historical information. Numbered keys (**FK1**, **UK1**, **UK2**) mark composite keys: the columns that share a number form one key. Time types are defined in §6.8.

#### `staff_user`
| Attribute | Notes |
|---|---|
| `staff_user_id` | **PK** |
| `username` | **CK** — unique login/handle used to identify the actor of a change |
| `full_name` | required |
| `role` | `MANAGER`, `ADMINISTRATOR`, `TUTOR`, `SYSTEM` |
| `is_active` | retire instead of delete |

Integrity: a `SYSTEM` actor named for the legacy import attributes migrated records honestly (AMB-13). History: no.

#### `tutor`
| Attribute | Notes |
|---|---|
| `tutor_id` | **PK** |
| `full_name` | required; stored as recorded (sample data has title + surname only, AMB-25) |
| `staff_user_id` | **FK** → `staff_user`, optional, **CK** (unique when present) — R9 |
| `is_active` | |

#### `subject`
| Attribute | Notes |
|---|---|
| `subject_id` | **PK** |
| `subject_name` | **CK**, unique ignoring case |

#### `tutor_subject` (associative)
| Attribute | Notes |
|---|---|
| `tutor_id` | **PK**, **FK** → `tutor` |
| `subject_id` | **PK**, **FK** → `subject` |
| `qualification_status` | `CONFIRMED` (from `tutors.csv`, or approved by staff) or `UNVERIFIED` (seen only in past sessions; kept so history loads, **not** a qualification) — AMB-01, AMB-28 |
| `confirmed_by` | **FK** → `staff_user`; required only when `CONFIRMED` |
| `confirmed_at` | `timestamptz`; required only when `CONFIRMED` |

Integrity: `confirmed_by` and `confirmed_at` are present if and only if the status is `CONFIRMED`. The status is deliberately **not** part of the key that sessions reference (see `tutoring_session` and §6.7).

#### `student`
| Attribute | Notes |
|---|---|
| `student_id` | **PK** |
| `full_name` | required; not unique (names are not identifiers) |
| `is_active` | |

#### `guardian`
| Attribute | Notes |
|---|---|
| `guardian_id` | **PK** |
| `full_name` | required |
| `phone` | text — leading zeros are significant (D) |
| `email` | **CK** when present, compared case-insensitively (DR-14) |

#### `student_guardian` (associative)
| Attribute | Notes |
|---|---|
| `student_id` | **PK**, **FK** → `student` |
| `guardian_id` | **PK**, **FK** → `guardian` |
| `relationship_to_student` | optional (not in sample data) |
| `is_primary_contact` | at most one primary contact per student |

#### `student_rate` — **H**
| Attribute | Notes |
|---|---|
| `student_rate_id` | **PK**; also part of **UK2** |
| `student_id` | **FK** → `student`; part of **UK1** and **UK2** |
| `effective_from` | `date` (Africa/Accra calendar date); **UK1** together with `student_id` — `UNIQUE (student_id, effective_from)` |
| `hourly_rate_ghs` | > 0 |
| `authorized_by` | **FK** → `staff_user` — who approved the change |
| `recorded_at` | `timestamptz` — when the row was entered into the system |
| `change_reason` | optional |

Integrity: **UK1** (`student_id`, `effective_from`) ⇒ at most one rate takes effect per student per day, so periods can never overlap (§9.1, DR-04). **UK2** (`student_rate_id`, `student_id`) is a technical key: `student_rate_id` alone is already unique, but this pair lets `session_participant` reference a rate *and its student* together, so a participation can never be billed at another student's rate (DR-16).

#### `tutoring_session` — **H** (current state; history in `session_reschedule` and `audit_log`)
| Attribute | Notes |
|---|---|
| `tutoring_session_id` | **PK** |
| `tutor_id` | part of **FK1** → `tutor_subject` (which references `tutor`) |
| `subject_id` | (`tutor_id`, `subject_id`) together are **FK1** → `tutor_subject` (DR-08) |
| `scheduled_start` | `timestamptz` — the **current** slot start |
| `duration_minutes` | > 0 |
| `max_participants` | ≥ 1; `1` means one-to-one |
| `status` | `SCHEDULED`, `HELD`, `CANCELLED` |
| `cancelled_by` | **FK** → `staff_user`; required only when `CANCELLED` |
| `cancelled_at` | `timestamptz`; required only when `CANCELLED` |
| `cancellation_party` | `STUDENT_FAMILY`, `TUTOR`, `CENTRE`, `UNKNOWN`; required only when `CANCELLED` |
| `cancellation_reason` | optional |

Integrity: **DR-01** — no two rows with the same `tutor_id` and status in (`SCHEDULED`, `HELD`) may have overlapping half-open slots (range construction: §6.8). DR-11 — the cancellation group is all-present or all-absent depending on status. DR-08 — the composite **FK1** guarantees a qualification record exists for every session; DR-17 — a *new* booking additionally needs that record to be `CONFIRMED`, which a foreign key cannot check, so it is enforced with the booking check in §6.7.

#### `session_participant` (associative) — **H** (outcomes are kept)
| Attribute | Notes |
|---|---|
| `tutoring_session_id` | **PK**, **FK** → `tutoring_session` |
| `student_id` | **PK**, **FK** → `student`; part of **FK1** |
| `attendance_status` | `BOOKED`, `ATTENDED`, `NO_SHOW`, `WITHDRAWN` |
| `withdrawn_at` | `timestamptz`; required only when `WITHDRAWN` |
| `withdrawal_reason` | optional |
| `applied_student_rate_id` | (`applied_student_rate_id`, `student_id`) together are **FK1** → `student_rate` **UK2** — the rate record used for billing |
| `applied_hourly_rate_ghs` | > 0 — the hourly rate actually billed, fixed when the participation became billable |

Integrity: the composite PK enforces DR-10. **FK1** makes the applied rate belong to the same student (DR-16). The two applied-rate columns are both present when `ATTENDED` and both absent otherwise (DR-18). Capacity (DR-09), "outcomes only on held sessions" (DR-15) and "the applied rate is the one in force on the session's date" span tables — see §6.7.

#### `session_reschedule` — **H**, insert-only
| Attribute | Notes |
|---|---|
| `session_reschedule_id` | **PK** |
| `tutoring_session_id` | **FK** → `tutoring_session` |
| `sequence_no` | 1, 2, 3 … ; **UK1** together with `tutoring_session_id` |
| `previous_start` (`timestamptz`), `previous_duration_minutes` | the slot it moved **from** |
| `new_start` (`timestamptz`), `new_duration_minutes` | the slot it moved **to** |
| `requested_by_party` | `STUDENT_FAMILY`, `TUTOR`, `CENTRE`, `UNKNOWN` |
| `reason` | optional |
| `rescheduled_by` | **FK** → `staff_user` |
| `recorded_at` | `timestamptz` — when the reschedule was entered |

Integrity: from-slot ≠ to-slot; each row's `previous_*` equals the prior row's `new_*`; the last row's `new_*` equals the session's current slot (cross-row rule, §15).

#### `progress_note`
| Attribute | Notes |
|---|---|
| `progress_note_id` | **PK** |
| (`tutoring_session_id`, `student_id`) | together **FK1** → `session_participant` |
| `note_text` | required, free-form |
| `recorded_by` | **FK** → `staff_user` |
| `recorded_at` | `timestamptz` |

Integrity: because the two columns form **one** composite reference to `session_participant`, a note can only be stored for a student who is a participant in that session (DR-19). There are deliberately no separate references to `tutoring_session` and `student`: they would add nothing and could disagree with each other. "Notes only for students who attended" (DR-15) is still a cross-table rule (§6.7).

#### `audit_log` — **H**, append-only
| Attribute | Notes |
|---|---|
| `audit_log_id` | **PK** |
| `entity_name` | which table changed |
| `entity_key` | the changed row's key, as text (composite keys serialized) — deliberately **not** a foreign key so entries survive any later change to the row |
| `action` | `INSERT`, `UPDATE`, `DELETE` |
| `before_state`, `after_state` | snapshots of the row (absent for insert / delete respectively) |
| `changed_by` | **FK** → `staff_user` |
| `changed_at` | `timestamptz` |

### 6.3 Referential actions (logical intent)

| Parent → child | On delete of parent | Business reason |
|---|---|---|
| `student` → `session_participant`, `student_rate` | **Restrict** | Attendance and rate history must outlive any attempt to delete the student; retire with `is_active` instead. |
| `tutor` → `tutoring_session`, `tutor_subject` | **Restrict** | A delivered session must always name its tutor. |
| `tutor_subject` → `tutoring_session` | **Restrict** | Cannot remove a qualification that past sessions relied on. |
| `subject` → `tutor_subject`, `tutoring_session` | **Restrict** | Revenue history is grouped by subject. |
| `tutoring_session` → `session_participant`, `session_reschedule` | **Restrict** | Sessions are cancelled, never deleted (AMB-16). |
| `session_participant` → `progress_note` | **Restrict** | Notes are part of the student's record. |
| `student_rate` → `session_participant` (applied rate) | **Restrict** | A rate that has been billed can never be deleted (HR-09). |
| `student` / `guardian` → `student_guardian` | **Cascade** | The link has no meaning without both people and holds no history of its own; its removal is still audited. Only possible for records with no other history. |
| `staff_user` → every actor column, `audit_log` | **Restrict** | An actor referenced by history can only be deactivated. |

Updates to keys: surrogate keys never change, so no update cascades are needed.

### 6.4 Normalization notes

| Problem in the exports (D) | Where it goes | Normal form issue removed |
|---|---|---|
| `tutors.subjects` = `"Maths; Science"` | `tutor_subject` rows | 1NF (multi-valued attribute) |
| Student and guardian details on every session row | `student`, `guardian`, `student_guardian` | 2NF/3NF (depend on the student, not the session) |
| `hourly_rate_ghs` on each session = current rate | `student_rate` by effective date | Transitive dependency (session → student → rate), and lost history |
| Reschedules as extra session rows linked by timestamp | one `tutoring_session` + `session_reschedule` rows | Duplicate entity identity |
| Names used as identifiers | surrogate keys | Ambiguous identifiers (two different "Mr Tetteh"s) |

Each relation's non-key attributes depend on the whole key and nothing but the key. Two deliberate points to defend:

- `session_reschedule` stores both the from-slot and the to-slot. The from-slot of reschedule *n* repeats the to-slot of *n − 1* **across rows**. This is not a 3NF violation (no attribute depends on a non-key attribute in the same row). It is kept on purpose: each reschedule is self-describing evidence for a dispute, and the chain is checked for consistency (§15).
- `session_participant.applied_hourly_rate_ghs` repeats the amount of the referenced rate record **at billing time**. It is kept on purpose (HR-09): it records *what was billed*, which is a different fact from *the rate on record*, and rate records may be corrected in place (§9.1). After a correction the two legitimately differ, so the billed amount is not determined by `applied_student_rate_id` and is not a transitive dependency. The billing write path and a test check that they are equal when the rate is applied.
- `max_participants` replaces a separate "format" flag: "one-to-one" is derived as `max_participants = 1`. This avoids a dependency between two non-key attributes.

### 6.5 How the model answers the business questions

| Q | Approach (logical, not SQL) | Expected result on sample data* |
|---|---|---|
| Q1 | Start from **all tutors**, outer-join their Held sessions in February with ≥ 1 attended participant, and count per tutor. | Adjei 13, Tetteh 12, Bonsu 7, **Owusu 0** (*depends on AMB-02) |
| Q2 | Attended participations in Held February sessions → subject; charge = `applied_hourly_rate_ghs` × `duration_minutes` / 60 (AMB-19), where the applied rate is the one in force on the session's local date when it was billed (AMB-04); sum by subject. | Computed in the SQL stage. |
| Q3 | Per student, count February participations where the student was a no-show or withdrew, or the session was cancelled; keep counts ≥ 2. Reschedules are not counted (AMB-06). | Selorm Agbeko (4) only. |
| Q4 | Find the Held Science session with Abena Osei as participant on local date 2025-02-19; list its reschedules by `sequence_no`; report the applied rate recorded on her participation, with its rate record. | 2 reschedules: 02-12 18:00 → 02-13 18:00 → 02-19 18:00; rate **GHS 60** (AMB-04). Her rate on the original booking date was GHS 50 — shown for context. |
| Q5 | Rate with the latest `effective_from` ≤ the given date. | Kojo Mensah on 2025-02-10: **GHS 60**. |

The model can represent all five required cases: tutors with zero sessions (outer join from `tutor`), revenue at historical rates (the applied rate recorded on each attended participation, taken from `student_rate` by date), repeated non-attendance (`session_participant` + `tutoring_session.status`), a full reschedule chain (`session_reschedule`) and a rate on any date (`student_rate`).

### 6.6 Mapping the sample data to the model

| Export status | `tutoring_session.status` | `session_participant.attendance_status` |
|---|---|---|
| `COMPLETED` | `HELD` | `ATTENDED` |
| `NO_SHOW` | `HELD` | `NO_SHOW` |
| `CANCELLED` | `CANCELLED` (`cancellation_party = UNKNOWN`) | `BOOKED` (outcome comes from the session) |
| `RESCHEDULED` (rows 36, 37) | — not a session — | — becomes `session_reschedule` rows 1 and 2 of the session that ended as row 38 |

Legacy actors and times that the exports do not record (who cancelled, who rescheduled, when) are attributed to the `SYSTEM` legacy-import actor at import time, never invented (AMB-13).

Two further mapping rules (revision 2):

- **Applied rates.** For every `ATTENDED` participation the seed sets `applied_student_rate_id` and `applied_hourly_rate_ghs` from the student's rate in force on the session's local date (AMB-03, AMB-04). A seed test checks every applied rate equals that lookup. The export's `hourly_rate_ghs` column is ignored: it shows today's rate, not the billed one.
- **Qualifications.** The 8 pairs in `tutors.csv` load as `CONFIRMED`, attributed to the legacy-import actor (AMB-28). The pairs seen only in `sessions.csv` load as `UNVERIFIED` (AMB-01).

### 6.7 Rules that span rows or tables

Some rules cannot be written as a single-table constraint or a foreign key. Each is enforced by the database itself, at the point of change, so no application code path can skip it. The exact mechanism (for example a trigger function) is a physical-design choice; the behaviour below is the model's commitment.

| Rule | When it is checked | How |
|---|---|---|
| **DR-09 capacity** | A participant is added, a withdrawn participant is reinstated, or `max_participants` is lowered | Lock the parent `tutoring_session` row for the rest of the transaction, count its participants that are not `WITHDRAWN`, and reject the change if the count would exceed `max_participants`. |
| **DR-17 confirmed qualification** | A session is booked, or its tutor or subject changes | Reject unless the matching `tutor_subject` row is `CONFIRMED`. |
| **DR-15 outcomes and notes** | Attendance is set; a note is added | Reject an outcome unless the session is `HELD`; reject a note unless the participation is `ATTENDED`. |
| **Applied rate** | A participation is marked `ATTENDED` | Set the applied rate to the student's rate in force on the session's local date (§6.8); reject if the student has none. |
| **Reschedule chain** | A reschedule is inserted | `sequence_no` is the next number; `previous_*` equals the session's current slot; the session's slot becomes `new_*`. |

**Why capacity needs a lock.** Under PostgreSQL's default isolation, two transactions adding the last two students to the same session can each count `max − 1` and both succeed. Locking the session row first makes adds to the **same** session queue behind each other: the second transaction waits, then counts the first student and is rejected. Different sessions are never blocked. Alternatives considered: serializable isolation (correct, but every transaction must handle retry errors); a stored participant counter with a check (needs the same maintenance logic and can drift); numbered seats with a unique key (fully declarative, but adds columns and copies capacity onto every participant). An application-only check is rejected because of the race above.

### 6.8 Time semantics

| Kind | Type | Columns | Meaning |
|---|---|---|---|
| Moment in time | `timestamptz` | `scheduled_start`, `previous_start`, `new_start`, `cancelled_at`, `withdrawn_at`, `confirmed_at`, every `recorded_at`, `changed_at` | An absolute instant. Stored internally in UTC; shown in the connection's time zone. |
| Business date | `date` | `effective_from` | A calendar day in the centre's time zone (Africa/Accra). Has no time and no zone. |

Implications (AMB-14):

- **Reporting** converts explicitly to Africa/Accra for "February" and "the session's day", instead of relying on the server or connection setting.
- **Applying a rate** compares `effective_from` with the session's Africa/Accra calendar date.
- **Java/JDBC** uses `java.time.OffsetDateTime` for `timestamptz` and `java.time.LocalDate` for `date`, via `setObject` / `getObject`. It never uses `java.sql.Timestamp` or the JVM's default time zone.
- **Legacy import** reads the export's zone-less times as Africa/Accra (`+00:00`).
- **Double-booking range.** The slot is `[scheduled_start, scheduled_start + duration_minutes)`. PostgreSQL only accepts time-zone-independent (immutable) expressions in the kind of constraint that prevents overlaps, and adding a general interval to a `timestamptz` is not. Adding a whole number of minutes never depends on the time zone, so the physical design builds the range with a small minutes-only helper. `duration_minutes` stays in the model; storing an end time instead was considered and rejected because it changes the model and the CSV mapping for no business gain.

---

## 7. Logical ERD

![Logical ERD — Bright Path Tutoring Centre](docs/erd/logical-erd.svg)

*Source:* [`docs/erd/logical-erd.svg`](docs/erd/logical-erd.svg) — an editable draw.io diagram in the same style and arrangement as the conceptual ERD (open it in draw.io / diagrams.net to change it). Each table lists its key markers (**PK**, **FK**, **UK**; numbered keys such as **FK1** are composite — §6.2), attribute names and types; primary-key attributes are underlined and separated from the other attributes by a rule. Crow's-foot notation is read as in §5.

Notes on the logical ERD:

- `tutoring_session` reaches `tutor` and `subject` through its composite **FK1** to `tutor_subject` (DR-08), which in turn references `tutor` and `subject`. The qualification status is not part of that key; new bookings additionally need `CONFIRMED` (DR-17, §6.7).
- `session_participant` **FK1** (`applied_student_rate_id`, `student_id`) references `student_rate` **UK2**; `progress_note` **FK1** (`tutoring_session_id`, `student_id`) references `session_participant`'s primary key.
- Minimum participations that the database does not enforce (a student has ≥ 1 guardian and ≥ 1 rate before billing; a guardian has ≥ 1 student) are drawn as optional (zero or more) here and flagged in §15.
- Types are generic except for time, which follows §6.8 (`timestamptz` for moments, `date` for business dates). Exact decimal precision and the document type for audit snapshots are physical-design decisions.

---

## 8. Relationship explanations

1. **Student ↔ Guardian (M:N via `student_guardian`).** The brief bills "the family". Siblings commonly share a guardian, and two parents commonly share responsibility for a child. A single FK in either direction would make one of those impossible. `is_primary_contact` says who to call or bill. *Pending AMB-08.*
2. **Tutor ↔ Subject (M:N via `tutor_subject`).** Each tutor teaches several subjects and each subject has several tutors (D). The link is also the rule "a tutor may only be booked for a subject they teach": every session references a `tutor_subject` row, and new bookings need it to be `CONFIRMED`.
3. **Tutor → Session (1:N).** A session has exactly one tutor, including group sessions (E: "one tutor teaches several students"). A tutor can have none (Ms Owusu).
4. **Subject → Session (1:N).** Revenue by subject (Q2) is read from the session, not the student or tutor.
5. **Session ↔ Student (M:N via `session_participant`).** The single most important decision for group readiness: the double-booking rule applies to the **session** (the tutor's slot) and attendance/billing apply to the **participation**. One-to-one is the case `max_participants = 1`.
6. **Student → Student rate (1:N).** Rates are per student (D: one rate per student in the export; the rate log is keyed by student). *Pending AMB-05.*
7. **Session → Reschedule (1:N).** A reschedule changes when a session happens, not which session it is. The bill, notes and attendance stay attached to one identity.
8. **Session participation → Progress note (1:N).** Notes are about one student's progress, so they hang off the participation — this works unchanged for groups.
9. **Staff user ↔ Tutor (optional 1:1).** Tutors who use the system are also staff users, so their changes are attributable; tutors without logins and office staff who are not tutors are both representable.
10. **Staff user → history rows and audit entries (1:N).** Every historical record names a real actor; "Centre manager" in the rate log becomes a staff user with role `MANAGER`. Staff users also confirm tutor qualifications (`tutor_subject.confirmed_by`).
11. **Student rate → Session participation (1:N, optional).** An attended participation records the rate record it was billed at and the amount. A rate record can be applied to many participations; a participation has at most one applied rate, and exactly one once attended. This makes a past charge independent of later rate corrections (HR-09).

---

## 9. Historical data strategy

### 9.1 Rate history (`student_rate`)

- **Effective-dated rows, insert-mostly.** A rate change is a new row with `effective_from`; the old row is never overwritten. The rate in force on date *d* is the row with the greatest `effective_from` ≤ *d*.
- **Effective start only — no stored end date (recommended).** Each rate implicitly ends the day before the next one starts. With (`student_id`, `effective_from`) unique, **overlapping periods are impossible by construction**, and there are no gaps to police. An end date would be derivable data that can drift out of step.
  *Alternative considered:* store `effective_to` and prevent overlaps with a range-exclusion rule. Needed only if a student can have *no* rate for a period (e.g. paused enrolment). Logged as AMB-23.
- **Effective date ≠ audit time.** `effective_from` is a business date ("from 15 Feb Kojo pays 70"); `recorded_at` is when someone typed it in. A rate can be recorded on 10 Feb to take effect on 15 Feb, or recorded late. Q2/Q4/Q5 use `effective_from`; accountability uses `recorded_at`, `authorized_by` and the audit log (HR-06).
- **Who.** `authorized_by` is the person who approved the change (the rate log's `changed_by`, D). The person who entered it is in the audit log.
- **Opening rates.** Students without a logged change get one opening row at their export rate; students with a logged change get an opening row at `old_rate_ghs`. The start date of opening rows is unknown (AMB-03).
- **Corrections.** A mistyped rate may be corrected in place; the audit log keeps the before/after. Corrections **never change what was already billed**: each attended participation keeps its own `applied_hourly_rate_ghs` (HR-09). A participation whose applied amount differs from its rate record's current amount was billed before a correction, so re-billing is an explicit business decision, not a silent side effect. A rate record that has been applied can never be deleted (§6.3); other rows are not deleted while sessions fall in their period (AMB-16).

### 9.2 Session history (`tutoring_session` + `session_reschedule`)

| Need | Where it lives |
|---|---|
| Original booking | The `previous_*` slot of reschedule #1 — or, if never rescheduled, the session's current slot. |
| Each subsequent reschedule | One `session_reschedule` row, numbered by `sequence_no`. |
| Previous and new times | `previous_start`/`previous_duration_minutes` and `new_start`/`new_duration_minutes` on each row. |
| Who made the change | `rescheduled_by`. |
| When it was made | `recorded_at`. |
| Why / on whose request | `reason`, `requested_by_party`. |
| Who booked or cancelled | Booking: audit log insert entry. Cancellation: `cancelled_by`, `cancelled_at`, `cancellation_party`, `cancellation_reason`. |
| Rate charged | Recorded on the participation (`applied_student_rate_id`, `applied_hourly_rate_ghs`) when it was marked attended: the rate in force on the session's (final) local date — §9.1, AMB-04, AMB-24. |

A full history is reconstructed by reading the session, its reschedules in `sequence_no` order, its participants and outcomes, and its audit entries in time order. Reschedule rows are **insert-only**; corrections to a session's current slot always go through a new reschedule row so the chain stays complete.

**Sample data:** export rows 36 → 37 → 38 become one session (current slot 2025-02-19 18:00, Held) with reschedule #1 (02-12 18:00 → 02-13 18:00) and #2 (02-13 18:00 → 02-19 18:00), both `requested_by_party = UNKNOWN` and attributed to the legacy-import actor.

### 9.3 Why not just the audit log?

The audit log could, in principle, reconstruct everything. Reschedules are modelled as first-class business data anyway because Q4 is a business question that must be answerable with a plain, readable query; and the audit log's snapshots are generic and harder to query reliably. The audit log is the safety net, not the primary source for business history.

---

## 10. Audit strategy

- **What is audited (proposed):** `student_rate`, `tutoring_session`, `session_participant`, `session_reschedule` (required by E: "a rate or a session"), plus `tutor_subject`, `student_guardian`, `guardian`, `student` (personal and contact data; A). Reference data (`subject`) and `audit_log` itself are not. *Pending AMB-13.*
- **What each entry holds:** which entity and row, the action, before and after snapshots, who, and when. Applying a rate to a participation and confirming a qualification are ordinary audited updates.
- **Immutable:** entries are only ever inserted — never updated or deleted, by anyone, including the application's own account. The `entity_key` is not a foreign key, so deleting or changing a business row can never remove its audit trail.
- **Who is the actor:** always a `staff_user`. The data-access layer must supply the acting user for every change; anonymous changes are rejected. Migrated data is attributed to a `SYSTEM` legacy-import user so the record is truthful ("imported, original actor unknown") rather than invented.
- **How it will be captured:** database-level capture (so no code path can skip it) vs. application-level capture (simpler, but bypassable). **Decision deferred to physical design** (AMB-13); this model works with either.

---

## 11. Future group-session considerations

| Need | How the model supports it |
|---|---|
| One tutor, several students | One `tutoring_session` with `max_participants` > 1 and several `session_participant` rows. No new tables. |
| Individual attendance | `attendance_status` per participant. |
| Individual billing | Each attended participation records the rate it was billed at (`applied_student_rate_id`, `applied_hourly_rate_ghs`); by default that is the student's own rate (AMB-15). |
| Session-wide cancellation | `tutoring_session.status = CANCELLED`, with who/when/party/reason on the session; every participant's outcome follows from it. |
| Individual withdrawal | `attendance_status = WITHDRAWN` + `withdrawn_at`, `withdrawal_reason`; others are unaffected. |
| Tutor cannot run two overlapping sessions | DR-01 is defined on the **session**, by tutor and time, regardless of how many students it has. It no longer says "two students"; it says "two sessions" — which is the same rule for one-to-one and correct for groups. |
| Capacity | `max_participants` per session; non-withdrawn participants ≤ capacity, enforced under concurrency by locking the session row (§6.7). |
| Group pricing | Not given by the business, so not modelled. If it arrives, it can be added as a pricing rule keyed by session or capacity, or by changing how the applied rate is chosen — the applied-rate columns already hold whatever was billed — without changing existing tables (AMB-15, AMB-24). |

**Open risks for groups:** a student could be booked into two overlapping sessions (no business rule says this is forbidden — AMB-21); a minimum group size and mixed-subject groups are not covered.

---

## 12. Ambiguity log

### 12.1 Summary

| ID | Topic | Proposed decision | Reviewer confirmation |
|---|---|---|---|
| AMB-01 | Tutor–subject conflicts | Composite FK to `tutor_subject`; session-only pairs loaded as `UNVERIFIED`, not as qualifications | Mechanism: **RV**. Pairs: **Required** (manager) |
| AMB-02 | Sessions 39 and 40 | Load 39; reject 40 and document it | **Required** |
| AMB-03 | Opening rate dates | 2025-02-01 for all opening rates, labelled assumed | **Required** |
| AMB-04 | Rate for a rescheduled session | Rate on the date it actually took place | **Required** |
| AMB-05 | Rates per student? | Yes, per student, not per subject/tutor | Recommended |
| AMB-06 | Reschedules as attendance failures | Not counted | **Required** |
| AMB-07 | Who cancelled; counting in Q3 | Record the party; count all cancellations for now | **Required** |
| AMB-08 | Guardian ↔ student cardinality | M:N with a primary contact | **Required** |
| AMB-09 | Guardian "Mr Tetteh" vs tutor "Mr Tetteh" | Different people | Recommended |
| AMB-10 | Progress notes: reliability and storage | Keep as-is in relational DB, separate table | **Required** |
| AMB-11 | Which statuses occupy a slot | Scheduled and Held | **Required** |
| AMB-12 | Back-to-back sessions | Allowed (half-open slots) | Recommended |
| AMB-13 | Audit actors, scope, mechanism | Staff users + SYSTEM import actor; listed tables; mechanism at physical design | **Required** |
| AMB-14 | Time zones | `timestamptz` for moments, `date` for business dates; report in Africa/Accra | **RV** (finding 5) |
| AMB-15 | Group pricing and capacity | Own-rate per student; capacity per session | **Required** |
| AMB-16 | Meaning of DELETE | Restrict when history exists; retire instead | **Required** |
| AMB-17 | Mapping export statuses | Held/Cancelled + per-student outcome | **Required** |
| AMB-18 | Are no-shows billed? | No (not revenue) | **Required** |
| AMB-19 | Charge formula | rate × minutes / 60 | Recommended |
| AMB-20 | Identity of a rescheduled session | One session, keeps the original booking's identity | Recommended |
| AMB-21 | Student double-booking | Not enforced in the database | Recommended |
| AMB-22 | Guardian email case duplicate | One guardian; emails compared case-insensitively | Recommended |
| AMB-23 | Rate end dates | Start date only | Recommended |
| AMB-24 | Store the charged rate or derive it | Record rate reference **and** amount on the attended participation | **RV** (finding 1) |
| AMB-25 | Name formats and identifiers | Store as recorded; surrogate keys | Recommended |
| AMB-26 | Sessions with no participants | Allowed while Scheduled | Recommended |
| AMB-27 | Enrollment | Not modelled | Recommended |
| AMB-28 | Does `tutors.csv` count as confirmed? | Yes — `CONFIRMED`, attributed to the import actor | **Required** |
| AMB-29 | Withdrawing a qualification | Not modelled; deletion refused once sessions exist | Recommended |
| AMB-30 | Does a withdrawn student free a place? | Yes | Recommended |

### 12.2 Entries

#### AMB-01 — Tutors teaching subjects not on their list
| | |
|---|---|
| **Ambiguity** | Is `tutors.csv` the authoritative list of what each tutor may teach? |
| **Evidence** | 18 of 41 sessions (44%) pair a tutor with a subject not on their list: Tetteh teaching English/French (2, 4, 12, 13, 14, 15, 16, 22); Bonsu teaching Science (5, 17, 25); Adjei teaching English/French (8, 19, 23, 26, 28, 29, 32). 17 of these are Completed or No-show; one (15) is Cancelled. |
| **Options** | (a) Enforce qualifications and reject the 18 sessions. (b) Enforce, and treat the session-only pairs as qualifications. (c) Enforce with a status: session-only pairs are recorded as `UNVERIFIED`, which satisfies the reference for history but does not permit new bookings. (d) Do not enforce qualifications at all. (e) Change the sessions' subjects. |
| **Decision** | **(c)** — revision 2, reviewer finding 2. Every session references `tutor_subject` through the composite **FK1** (DR-08). The `tutors.csv` pairs are `CONFIRMED` (AMB-28); the pairs seen only in sessions — Tetteh–English, Tetteh–French, Bonsu–Science, Adjei–English, Adjei–French — are `UNVERIFIED`. New bookings need `CONFIRMED` (DR-17, §6.7). Revision 1's option (b) is withdrawn: historical sessions are not evidence of a confirmed qualification. |
| **Justification** | (a) destroys almost half the revenue history; (b) gives unconfirmed pairs the same standing as the centre's list; (d) loses the rule for future bookings; (e) alters evidence. (c) keeps history intact, keeps every session tied to a real tutor–subject record, and keeps unconfirmed pairs visibly unconfirmed. |
| **Impact if wrong** | If the manager confirms a pair, its status changes to `CONFIRMED`; if a session was mis-recorded, that session is corrected and its `UNVERIFIED` pair can be removed. No structural change either way. |
| **Reviewer confirmation** | Mechanism: **RV**. Which `UNVERIFIED` pairs are real: **required from the manager.** |

#### AMB-02 — Sessions 39 and 40 (the double booking)
| | |
|---|---|
| **Ambiguity** | Which of two overlapping sessions is real, and how is the other kept? |
| **Evidence** | Both: Mr Adjei, Maths, 2025-02-25 13:00, 60 min, Completed — Adwoa Frimpong (39) and Kojo Mensah (40). The only tutor overlap in the data. `BUSINESS_QUESTIONS.md` confirms the data "contains a tutor who is double-booked". The 13:00 start is the only booking before 14:00. Row 40 carries an unrelated note ("Struggled with essay structure" on Maths). |
| **Options** | (a) Load 39, reject 40. (b) Load 40, reject 39. (c) Load both as one group session. (d) Load one and move the other to an invented slot or status. |
| **Proposed decision** | **(a).** Load 39 (lower ID, presumed booked first). Do not load 40; record it in the seed documentation as the rejected double booking, and show the database refusing it. |
| **Justification** | The business calls this a double booking that must be impossible; (c) reinterprets it as something the centre did not yet offer; (d) invents data. ID order is the only ordering evidence available. |
| **Impact if wrong** | Q1 for Adjei is 13 instead of 14; Q2 Maths revenue is 70 or 80 GHS lower depending on which row is kept; Kojo or Adwoa loses one attended session. |
| **Reviewer confirmation** | **Required** — and ideally the manager should say which booking happened. |

#### AMB-03 — Start date of rates without a recorded change
| | |
|---|---|
| **Ambiguity** | From when does each opening rate apply? |
| **Evidence** | `rate_changes.csv` gives old and new rates for Kojo (60→70) and Abena (50→60) from 2025-02-15. The other five students appear only with their current rate. Earliest session: 2025-02-03. |
| **Options** | (a) A fixed assumed date before all data (e.g. 2025-02-01). (b) The student's first session date. (c) Leave unknown (no rate before 2025-02-15) — breaks Q2. |
| **Proposed decision** | **(a)** 2025-02-01 for every opening rate, with `change_reason` stating it is an assumed opening balance. |
| **Justification** | Gives every February session a rate; any date ≤ 2025-02-03 yields identical answers; (b) ties a rate to an unrelated event. |
| **Impact if wrong** | If a student's rate changed during February without being logged, Q2 is wrong for that student. Not detectable from the data. |
| **Reviewer confirmation** | **Required.** |

#### AMB-04 — Which rate applies to a rescheduled session (the disputed bill)
| | |
|---|---|
| **Ambiguity** | Original booking date's rate or the date the session took place? |
| **Evidence** | Abena's Science session was booked for 02-12 (her rate: GHS 50) and took place on 02-19 (rate: GHS 60, from 02-15). Q2 says "charged at the rate that applied **on the day of each session**". |
| **Options** | (a) Rate on the day it took place. (b) Rate on the original booking date. (c) The lower of the two (customer-friendly). |
| **Proposed decision** | **(a)** — 60 GHS. Q4 output also shows the original-date rate (50) so staff can see why the parent is disputing it. |
| **Justification** | Matches Q2's wording and gives one consistent rule for all sessions. |
| **Impact if wrong** | Abena's bill is GHS 10 too high; if (b) is the policy, the query (not the model) changes — the model holds both dates. |
| **Reviewer confirmation** | **Required** (business policy). |

#### AMB-05 — Are rates per student?
| | |
|---|---|
| **Evidence** | Each student has exactly one rate across all subjects and tutors in the export; the rate log is keyed by student; Q5 asks for "a student's rate". |
| **Options** | Per student / per student-subject / per tutor / per session format. |
| **Proposed decision** | Per student, hourly, in GHS. |
| **Justification** | Only interpretation supported by the data and questions. |
| **Impact if wrong** | `student_rate` gains a subject or format column; existing rows remain valid as defaults. |
| **Reviewer confirmation** | Recommended. |

#### AMB-06 — Do reschedules count as attendance failures?
| | |
|---|---|
| **Evidence** | Q3 says "cancelled or missed (no-show)". Abena has 2 RESCHEDULED rows plus 1 NO_SHOW. |
| **Options** | (a) Not counted. (b) Counted. |
| **Proposed decision** | **(a).** A rescheduled session still happened; reschedules are not sessions in this model. |
| **Impact if wrong** | Abena would also appear in Q3 (3 events). |
| **Reviewer confirmation** | **Required.** |

#### AMB-07 — Who is responsible for a cancellation, and does it count against the student?
| | |
|---|---|
| **Evidence** | Two CANCELLED rows (15, 34) with no reason or party. Q3 counts "cancelled" without qualification. |
| **Options** | (a) Count every cancellation. (b) Count only family-initiated ones. |
| **Proposed decision** | Record `cancellation_party` (`UNKNOWN` for legacy); Q3 counts all cancellations now (literal reading), and can switch to (b) without a model change. |
| **Justification** | A tutor cancelling should not make a student look like they are slipping, but the data cannot tell the difference today. |
| **Impact if wrong** | Students could be flagged for the centre's cancellations. Selorm qualifies either way via two no-shows. |
| **Reviewer confirmation** | **Required.** |

#### AMB-08 — Guardian–student cardinality
| | |
|---|---|
| **Evidence** | Sample: exactly one guardian per student, none shared. Brief: sessions "are billed to the family". |
| **Options** | (a) Guardian 1:N students (FK on student). (b) Student 1:N guardians. (c) M:N with a primary contact. |
| **Proposed decision** | **(c).** |
| **Justification** | Siblings sharing a parent and two parents per child are both normal; (a) or (b) would each need a rebuild for the other case. The cost is one associative table. |
| **Impact if wrong** | Slight extra complexity if the centre truly has one guardian per student. |
| **Reviewer confirmation** | **Required.** |

#### AMB-09 — Guardian "Mr Tetteh" and tutor "Mr Tetteh"
| | |
|---|---|
| **Evidence** | Fiifi Tetteh's guardian is "Mr Tetteh" (0559990004, tetteh.g@example.com). The tutor is also "Mr Tetteh" and teaches Fiifi (sessions 13, 18). No tutor contact details exist. |
| **Options** | (a) Different people. (b) The same person in two roles. |
| **Proposed decision** | **(a)** — separate `guardian` and `tutor` rows. |
| **Justification** | A shared surname is not evidence of identity; merging would need a person supertype (rejected, §4.2). |
| **Impact if wrong** | A possible conflict of interest (a tutor teaching his own child) would be invisible. Can be flagged later without a model change. |
| **Reviewer confirmation** | Recommended. |

#### AMB-10 — Progress notes: reliability and storage
| | |
|---|---|
| **Evidence** | Brief: notes "vary a great deal in shape and length"; the manager is unsure where they belong. Data: 21 notes, only 4 distinct texts, often unrelated to the subject (e.g. "Fractions now solid" on English sessions 2 and 4). |
| **Options** | Storage: relational table / text column on participation / document store. Data: load as-is / drop / load flagged as legacy. |
| **Proposed decision** | Separate `progress_note` table in the relational DB, attached to the participation. Load legacy notes as-is, attributed to the legacy-import actor, without correcting them. Final store recommendation goes in the design rationale. |
| **Justification** | Notes are few, always read with a session and student, and need the same backups, access control and audit as everything else. A document store adds a second system with no query that needs it. Notes are historical evidence even when they look wrong. |
| **Impact if wrong** | If notes become large and structured (rubrics, attachments), a document column or store can be added behind the same entity. |
| **Reviewer confirmation** | **Required.** |

#### AMB-11 — Which statuses occupy a tutor's slot
| | |
|---|---|
| **Evidence** | Rule: a tutor "can never be booked for two students in the same slot". Export rows 36/37 (RESCHEDULED) and 15/34 (CANCELLED) no longer use their slots. |
| **Options** | (a) Every row blocks. (b) Scheduled and Held block; Cancelled frees the slot. |
| **Proposed decision** | **(b).** Rescheduled slots are freed automatically because the session moves. |
| **Impact if wrong** | Under (a) a cancelled slot could never be re-booked. |
| **Reviewer confirmation** | **Required.** |

#### AMB-12 — Back-to-back sessions
| | |
|---|---|
| **Evidence** | Six back-to-back pairs in the data (e.g. Bonsu 15:00, 16:00, 17:00 on 02-05), all 60 min. |
| **Proposed decision** | Allowed: slots are half-open `[start, end)`. No travel or break time is assumed. |
| **Impact if wrong** | If a buffer is required, the rule gains a gap but the model is unchanged. |
| **Reviewer confirmation** | Recommended. |

#### AMB-13 — Audit actors, audited entities, capture mechanism
| | |
|---|---|
| **Evidence** | Brief: "who changed it and when" for rates and sessions. The rate log records only the role "Centre manager"; no other actor data exists. |
| **Options** | Actors: free-text names / staff user records. Scope: rates and sessions only / all business tables. Mechanism: database-level / application-level. |
| **Proposed decision** | Actors are `staff_user` rows; legacy records are attributed to a `SYSTEM` import user and "Centre manager" becomes a `MANAGER` user. Scope as listed in §10. Mechanism decided at physical design. |
| **Justification** | Free text cannot be validated or deactivated; attributing unknowns to an explicit import actor is honest. |
| **Impact if wrong** | Under-auditing loses accountability; over-auditing costs storage only. |
| **Reviewer confirmation** | **Required.** |

#### AMB-14 — Time zones
| | |
|---|---|
| **Evidence** | Export times have no zone (`2025-02-03 16:00`). The centre is in Ghana (GHS; Ghanaian names and phone numbers), which uses UTC+0 with no daylight saving. |
| **Decision** | Revision 2, reviewer finding 5: every moment is `timestamptz`; `effective_from` is a `date` in Africa/Accra; legacy times are read as Africa/Accra; reports convert explicitly to Africa/Accra; JDBC uses `OffsetDateTime` / `LocalDate`. Full list and implications in §6.8. |
| **Impact if wrong** | None today (UTC+0); prevents silent errors if the server, the JVM or a future branch uses another zone. |
| **Reviewer confirmation** | **RV.** Business confirmation only needed if the centre ever operates outside Ghana. |

#### AMB-15 — Group pricing and capacity
| | |
|---|---|
| **Evidence** | Brief: group sessions are coming; no pricing or size given. |
| **Options** | Each student pays their own hourly rate / a group rate / a split of the tutor's fee. |
| **Proposed decision** | Not modelled beyond: each attended participation is charged at the student's own rate (current rule); `max_participants` per session. |
| **Justification** | Inventing a pricing model would be speculation; the structure allows adding one later (§11). |
| **Impact if wrong** | Group revenue in Q2 would be overstated if groups are cheaper per student. |
| **Reviewer confirmation** | **Required** (ask the manager). |

#### AMB-16 — What DELETE means for historical records
| | |
|---|---|
| **Evidence** | Brief: history must be reconstructable; the Java layer must offer full CRUD including delete. |
| **Options** | (a) Hard delete with cascade. (b) Hard delete only when nothing depends on the row; otherwise retire (`is_active = false`). (c) Soft delete everywhere. |
| **Proposed decision** | **(b).** Sessions are cancelled, never deleted; rates, reschedules and audit entries are never deleted. |
| **Justification** | (a) destroys history; (c) hides records from every query and complicates all of them. (b) keeps DELETE honest — it works for mistakes, and the database refuses it where history exists. |
| **Impact if wrong** | If true erasure is needed (e.g. a privacy request), a separate anonymisation process is required. |
| **Reviewer confirmation** | **Required.** |

#### AMB-17 — Mapping export statuses to the model
| | |
|---|---|
| **Evidence** | Export statuses: COMPLETED 33, NO_SHOW 4, CANCELLED 2, RESCHEDULED 2. There is no "scheduled" status. |
| **Proposed decision** | As §6.6: session `HELD` or `CANCELLED`; per-student `ATTENDED` / `NO_SHOW`; RESCHEDULED rows become reschedule events. "Completed" in Q1 = Held with ≥ 1 attended. |
| **Justification** | Separates what happened to the slot from what happened to each student — required for groups. |
| **Impact if wrong** | If a one-to-one no-show should count as a delivered session for the tutor, Q1 changes (Bonsu +3, Adjei +1). |
| **Reviewer confirmation** | **Required.** |

#### AMB-18 — Are no-shows billed?
| | |
|---|---|
| **Evidence** | Q2 counts revenue for **completed** sessions only. No policy on no-show fees. |
| **Proposed decision** | No-shows produce no revenue. |
| **Impact if wrong** | Q2 understates revenue; a query change only. |
| **Reviewer confirmation** | **Required.** |

#### AMB-19 — Charge formula
| | |
|---|---|
| **Evidence** | Rates are hourly; every duration is 60 minutes. |
| **Proposed decision** | Charge = `hourly_rate_ghs × duration_minutes / 60`, rounded to 2 decimal places per participation. |
| **Impact if wrong** | Only non-60-minute sessions are affected; none exist yet. |
| **Reviewer confirmation** | Recommended. |

#### AMB-20 — Identity of a rescheduled session
| | |
|---|---|
| **Evidence** | Export creates a new row (and ID) per reschedule: 36 → 37 → 38, linked by timestamp. |
| **Options** | (a) One session, updated, with reschedule history. (b) A new session per reschedule, linked to its predecessor. |
| **Proposed decision** | **(a).** Legacy IDs: the merged session is traceable to export rows 36, 37 and 38 in the seed documentation. |
| **Justification** | Bills, notes and attendance attach to one identity; no orphaned "rescheduled" rows to exclude from every report; the slot frees automatically. |
| **Impact if wrong** | Under (b), Q4 walks a chain of sessions instead of a list of events. |
| **Reviewer confirmation** | Recommended. |

#### AMB-21 — Can a student be double-booked?
| | |
|---|---|
| **Evidence** | Only tutors are covered by the stated rule. No student overlaps exist in the data (two back-to-back pairs only). |
| **Proposed decision** | Not enforced in the database; a booking-time check in the application is suggested. |
| **Justification** | The rule is not stated; enforcing it would require copying session times onto participations. |
| **Impact if wrong** | A student could be booked into two overlapping sessions. |
| **Reviewer confirmation** | Recommended. |

#### AMB-22 — Guardian email letter case
| | |
|---|---|
| **Evidence** | Fiifi Tetteh's guardian: `tetteh.g@example.com` (rows 13, 18, 26) and `TETTEH.G@example.com` (row 41); same name and phone. |
| **Proposed decision** | One guardian; emails stored lowercase and unique regardless of case. |
| **Reviewer confirmation** | Recommended. |

#### AMB-23 — Rate end dates
| | |
|---|---|
| **Options** | (a) Store `effective_from` only. (b) Store `effective_from` and `effective_to` with an overlap-exclusion rule. |
| **Proposed decision** | **(a)** (see §9.1). |
| **Impact if wrong** | If students can be rate-less for a period (paused), switch to (b); existing data converts mechanically. |
| **Reviewer confirmation** | Recommended. |

#### AMB-24 — Store the rate actually charged, or derive it?
| | |
|---|---|
| **Evidence** | Q2: "charged at the rate that applied on the day". No invoice data exists. |
| **Options** | (a) Derive from `student_rate` each time. (b) Store only a reference to the rate record. (c) Store only the amount. (d) Store both, when the participation becomes billable. (e) Keep (a) but make rate records immutable. |
| **Decision** | **(d)** — revision 2, reviewer finding 1. `session_participant` gains `applied_student_rate_id` (composite **FK1** with `student_id`, so it must be the same student's rate) and `applied_hourly_rate_ghs`, both set when the participation is marked `ATTENDED` and absent otherwise. Revision 1's option (a) is withdrawn. |
| **Justification** | Under (a), correcting a rate in place silently changes every past charge in its period — the audit log shows the correction but reports would still change. (b) has the same flaw. (c) freezes the amount but loses where it came from. (e) cannot record a same-day correction, because (`student_id`, `effective_from`) is unique. (d) freezes the billed amount and keeps its source, and a difference between the two after a correction is visible and deliberate. |
| **Trade-off accepted** | `applied_hourly_rate_ghs` repeats the rate record's amount at billing time — a deliberate historical fact, not a 3NF violation (§6.4). |
| **Reviewer confirmation** | **RV.** Billing happens on marking `ATTENDED`; no-show billing remains AMB-18. |

#### AMB-25 — Name formats and identifiers
| | |
|---|---|
| **Evidence** | Tutors and guardians are "Mr/Ms/Mrs + surname"; students have full names; every export uses names as keys. |
| **Proposed decision** | Store names as recorded in one `full_name` attribute; identify every record by a surrogate key; never match on names after import. |
| **Reviewer confirmation** | Recommended. |

#### AMB-26 — Sessions with no participants
| | |
|---|---|
| **Evidence** | A group could be scheduled before students sign up. |
| **Proposed decision** | Allowed while `SCHEDULED`; a `HELD` session must have ≥ 1 participant (cross-row rule, §15). |
| **Reviewer confirmation** | Recommended. |

#### AMB-27 — Enrollment
| | |
|---|---|
| **Evidence** | Brief: "Students enroll". No enrollment data or question. |
| **Proposed decision** | Not modelled; `student.is_active` represents an enrolled student. |
| **Impact if wrong** | Add an enrollment entity later; no existing table changes. |
| **Reviewer confirmation** | Recommended. |

#### AMB-28 — Does `tutors.csv` count as confirmed qualifications?
| | |
|---|---|
| **Ambiguity** | The reviewer ruled that historical **session** assignments are not confirmed qualifications. Is the tutor list itself confirmed? |
| **Evidence** | `BUSINESS_QUESTIONS.md` describes `tutors.csv` as "the tutors and the subjects they teach". Nothing records who approved it or when. |
| **Options** | (a) `CONFIRMED`, attributed to the legacy-import actor at import time. (b) `UNVERIFIED` until the manager confirms each pair — then no tutor could be booked at all until that happens. |
| **Proposed decision** | **(a).** |
| **Justification** | It is the centre's own declared list, unlike pairs inferred from past sessions. Attributing it to the import actor is honest about not knowing who approved it. |
| **Impact if wrong** | A tutor could be booked for a subject the manager has not actually approved (e.g. Ms Owusu, who has no sessions to corroborate her list). |
| **Reviewer confirmation** | **Required.** |

#### AMB-29 — Withdrawing a qualification
| | |
|---|---|
| **Evidence** | Nothing in the brief or data. |
| **Options** | (a) Delete the `tutor_subject` row. (b) Add a `REVOKED` status. (c) Not modelled yet. |
| **Proposed decision** | **(c).** A qualification with no sessions can be deleted; once sessions reference it, deletion is refused (§6.3). If withdrawal is needed, a `REVOKED` status value can be added without changing any table's structure. |
| **Impact if wrong** | A tutor who should no longer teach a subject can still be booked for it until the status is added. |
| **Reviewer confirmation** | Recommended. |

#### AMB-30 — Does a withdrawn student free a place?
| | |
|---|---|
| **Evidence** | Nothing in the brief; group sessions are new. |
| **Options** | (a) Yes — capacity counts participants that are not `WITHDRAWN`. (b) No — every participant row counts. |
| **Proposed decision** | **(a).** |
| **Justification** | A withdrawn student will not attend; holding their place would leave groups artificially full. |
| **Impact if wrong** | Groups could accept more students than the centre intends; the capacity check changes, not the model. |
| **Reviewer confirmation** | Recommended. |

---

## 13. Requirements traceability matrix

"Component" names the future deliverable, not code. **TBD** = needs a design decision first.

| Requirement | Entity / relationship | Proposed database rule | Future component | Planned test |
|---|---|---|---|---|
| DR-01, GR-05 | `tutoring_session` (tutor, slot, status) | Exclusion of overlapping active slots per tutor | DDL constraint | Insert a second overlapping session for the same tutor → rejected; reproduce sessions 39/40 → rejected |
| DR-02 | `tutoring_session` | Half-open slot comparison | DDL constraint | Insert 15:00–16:00 then 16:00–17:00 → both accepted |
| DR-03, AMB-11 | `tutoring_session.status` | Cancelled sessions excluded from the overlap rule | DDL constraint | Cancel a session, book the same slot → accepted |
| DR-04, HR-01 | `student_rate` | **UK1** `UNIQUE (student_id, effective_from)` | DDL constraint | Insert two rates same student same date → rejected |
| DR-05, DR-06 | `student_rate`, `tutoring_session` | Rate > 0; duration > 0 | DDL checks | Insert 0 / negative → rejected |
| DR-07 | statuses, parties | Fixed vocabularies | DDL checks / lookup (TBD) | Insert unknown status → rejected |
| DR-08, AMB-01 | `tutor_subject` → `tutoring_session` | Composite **FK1** (`tutor_id`, `subject_id`) | DDL FK + seed | Book a pair with no `tutor_subject` row → rejected |
| DR-17, AMB-28 | `tutor_subject.qualification_status` | New bookings need `CONFIRMED` | Database-side booking check (§6.7) | Book against an `UNVERIFIED` pair → rejected; legacy sessions on `UNVERIFIED` pairs load |
| DR-09, AMB-30 | `session_participant`, `max_participants` | Lock session row, count non-withdrawn, compare (§6.7) | Database-side check (mechanism at physical design) | Add 2nd student to a capacity-1 session → rejected; two concurrent transactions take the last place → exactly one succeeds; lower `max_participants` below the count → rejected; withdraw then re-add → accepted |
| DR-10 | `session_participant` | Composite PK | DDL PK | Add the same student twice → rejected |
| DR-11 | `tutoring_session` | Cancellation fields iff `CANCELLED` | DDL check | Cancel without party → rejected |
| DR-12, AMB-16 | all FKs | Restrict on history | DDL referential actions; DAO delete | Delete a student with sessions → refused; delete a new student → succeeds |
| DR-13, HR-05 | `audit_log` | Insert-only | TBD (permissions / mechanism) | Update or delete an audit row → refused |
| DR-14, AMB-22 | `subject`, `guardian` | Case-insensitive uniqueness | DDL unique index | Insert `TETTEH.G@…` when `tetteh.g@…` exists → rejected |
| DR-15 | `session_participant`, `progress_note` | Outcomes only on Held sessions; notes only for attended | Database-side check (§6.7) | Mark `ATTENDED` on a Scheduled session → rejected |
| DR-16 | `session_participant` → `student_rate` | Composite **FK1** (`applied_student_rate_id`, `student_id`) → **UK2** | DDL FK + unique key | Apply another student's rate record → rejected |
| DR-18 | `session_participant` | Applied-rate fields iff `ATTENDED` | DDL check | Mark `ATTENDED` without a rate, or set a rate on a no-show → rejected |
| DR-19 | `progress_note` → `session_participant` | Composite **FK1** (`tutoring_session_id`, `student_id`) | DDL FK | Add a note for a student not in the session → rejected |
| HR-09, AMB-24 | `session_participant`, `student_rate` | Applied rate set when attended; Restrict delete of applied rate | Attendance write path (§6.7); Q2/Q4 SQL | Correct a rate after billing → applied amount unchanged; delete an applied rate → refused; seed: every applied rate equals the history lookup |
| HR-02, RR-05 | `student_rate` | Latest `effective_from` ≤ date | Q5 SQL | Kojo 2025-02-10 → 60; 2025-02-15 → 70 |
| HR-03, HR-04, RR-04 | `session_reschedule`, `student_rate` | Unique (`session`, `sequence_no`); chain consistency (TBD) | Q4 SQL; seed | Abena 02-19 → 2 reschedules in order, rate 60 |
| HR-06 | `student_rate` | `effective_from` and `recorded_at` both required | DDL | Future-dated rate does not affect today's lookup |
| HR-07, RR-03 | `session_participant`, `tutoring_session` | Restrict deletes | Q3 SQL | Selorm Agbeko returned with 4; nobody else |
| HR-08, AMB-13 | `audit_log` | Every change to audited tables logged with actor | TBD (trigger vs application) | Change a rate → one audit entry with before/after and actor |
| RR-01 | `tutor` ⟕ `tutoring_session` | Outer join from tutor | Q1 SQL | Ms Owusu present with 0; totals per AMB-02 |
| RR-02 | `session_participant`, `subject` | Applied rate × duration | Q2 SQL | Hand-computed revenue per subject matches |
| RR-06, HR-10, AMB-14 | all time columns (§6.8) | `timestamptz` / `date`; explicit Africa/Accra conversion | DDL types; SQL; JDBC mapping | Session at 2025-02-28 23:30 local counted in February; `OffsetDateTime` round-trip through JDBC preserves the instant |
| FR-01–FR-09, FR-13 | all core entities | — | Seed script; Java DAO for two entities (**TBD which**) | CRUD round-trip per DAO entity |
| FR-10, GR-01–GR-04, GR-06 | `tutoring_session`, `session_participant` | Capacity; withdrawal fields | DDL; seed example of a group session | 3 students in one group session; one withdraws; tutor overlap still rejected |
| FR-12 | `is_active` columns | — | DDL; DAO | Retired tutor still appears in historical Q1 |

---

## 14. Decisions requiring reviewer approval

### 14.1 Confirmed at the modelling check-in (revision 2)

- **Finding 1 / AMB-24** — record `applied_student_rate_id` and `applied_hourly_rate_ghs` on attended participations.
- **Finding 2 / AMB-01** — composite FK from `tutoring_session` to `tutor_subject`; session-only pairs are `UNVERIFIED`; new bookings need `CONFIRMED`.
- **Finding 3** — `progress_note` references `session_participant` through one composite FK.
- **Finding 4** — capacity enforced in the database by locking the session row (§6.7).
- **Finding 5 / AMB-14** — `timestamptz` for moments, `date` for business dates, Africa/Accra for reporting (§6.8).
- **Finding 6** — `UNIQUE (student_id, effective_from)` on `student_rate`.

### 14.2 Still awaiting confirmation

1. **AMB-01 / AMB-28** — `tutors.csv` pairs `CONFIRMED`; which session-only `UNVERIFIED` pairs are real (manager).
2. **AMB-02** — Keep session 39, reject session 40.
3. **AMB-03** — Opening rates effective 2025-02-01.
4. **AMB-04** — Rescheduled sessions billed at the rate on the day they took place (Abena: GHS 60).
5. **AMB-06 / AMB-07** — Q3 counts no-shows, withdrawals and all cancellations; not reschedules.
6. **AMB-08** — Guardian ↔ student is many-to-many with a primary contact.
7. **AMB-10** — Progress notes in a relational table attached to the participation; legacy notes loaded unchanged.
8. **AMB-11** — Only Scheduled and Held sessions occupy a tutor's slot.
9. **AMB-13** — Staff users as audit actors, a SYSTEM legacy-import actor, and the audited tables in §10.
10. **AMB-15 / AMB-18** — Each attended student pays their own rate; no-shows are not revenue; group pricing deferred.
11. **AMB-16** — DELETE restricted where history exists; retire with `is_active`.
12. **AMB-17** — Session status (Scheduled / Held / Cancelled) separated from per-student attendance; "completed" = Held with ≥ 1 attended.
13. **AMB-30** — A withdrawn student frees a place in a group.
14. **Which two entities get the Java DAO** — suggested `student` and `tutor` (both have a meaningful delete rule to demonstrate); to be confirmed before implementation.

---

## 15. Known limitations and concerns

- **Some rules cannot be declared as simple constraints.** Capacity (DR-09), confirmed qualifications for new bookings (DR-17), outcomes only on held sessions (DR-15), the applied rate being the one in force on the session's date, a held session having ≥ 1 participant (AMB-26), and reschedule chain consistency (§9.2) span rows or tables. Their behaviour is fixed in §6.7; the exact mechanism is part of physical design.
- **Minimum participation is not enforced**: a student with no guardian or no rate, or a guardian with no student, can exist briefly. Booking should check a rate exists.
- **`UNVERIFIED` qualifications (AMB-01)** keep 18 historical sessions linked to tutor–subject pairs the manager has not confirmed. Reports may want to flag those sessions until the pairs are reviewed.
- **The capacity lock** serializes changes to one session's participants; this is negligible at the centre's scale but is a deliberate concurrency cost.
- **The double-booking range** needs a minutes-only helper because PostgreSQL rejects time-zone-dependent expressions in that kind of constraint (§6.8).
- **The audit log's snapshot columns are generic documents**, intentionally outside the normalized model; they are evidence, not something to query routinely.
- **Legacy-import attribution** means "who" and "when" for historical cancellations and reschedules are honestly unknown; the model makes that explicit rather than hiding it.
- **The HELD / "completed" distinction** must be explained in the Q1 note so readers do not equate "held" with "delivered".

---

## 16. Revision log

| Revision | Change | Reason |
|---|---|---|
| 1 | Initial draft for the modelling check-in. | — |
| 2 | Applied-rate columns and composite FK on `session_participant`; **UK2** on `student_rate`; new relationship R12 in both ERDs. | Finding 1: past charges must not change when rate history is corrected. |
| 2 | `tutor_subject.assignment_source` replaced by `qualification_status`, `confirmed_by`, `confirmed_at`; DR-17; AMB-01 revised; AMB-28, AMB-29 added. | Finding 2: historical session assignments are not confirmed qualifications. |
| 2 | `progress_note` composite **FK1** made explicit in text and diagram; DR-19. | Finding 3 (already modelled; clarified). |
| 2 | Capacity enforcement and concurrency defined (§6.7); AMB-30 added. | Finding 4. |
| 2 | Time semantics defined (§6.8): `timestamptz` / `date`, Africa/Accra, JDBC types, range helper; AMB-14 revised; HR-10. | Finding 5. |
| 2 | `UNIQUE (student_id, effective_from)` shown as **UK1** in text and diagram. | Finding 6 (already modelled; clarified). |
| 3 | Section 17 added: corrections after implementation, the approval terms, `legacy_exclusion`, the progress-note audit and the `monthly_tutor_summary` view. | Rubric assessment: the draft must agree with the schema. |
| 4 | Conceptual ERD: TUTOR_QUALIFICATION drawn as an associative entity (§17.2 row 10). Blank student and tutor names refused (§17.5). Status transitions and the legacy-import exception corrected (§17.2 rows 13–14). | Rubric assessment and reassessment. |
| 5 | Student double-booking refused (AMB-21 revised); `tutor`, `subject` and `staff_user` audited; `legacy_exclusion` drawn in the logical ERD; blank names refused on every table; inactive students and tutors take no new bookings; one status for every open decision (§17.2 rows 4, 14 and 15, §17.3, §17.4, §17.6). | Closing the open risks in §11 and §15. |

---

## 17. Revision 3 — after implementation (2026-12-11)

### 17.1 Approval terms used in every document

| Term | Meaning |
|---|---|
| **Approved** | A design decision accepted by the reviewer for implementation (the revision 2 check-in, §14.1) and then built. |
| **Adopted, awaiting the manager's confirmation** | A business fact only the centre manager can confirm. The proposed answer is built and tested, and its "impact if wrong" is documented. Every §14.2 item except item 14 is of this kind (§17.3): building a decision does not confirm it. |

So "the approved model" (for example in the existing-system assessment) means the design; "awaiting confirmation" (§14.2, DDL_DESIGN §13, SEED_DATA §10) means the business facts behind it. They do not contradict each other.

### 17.2 Corrections to the draft

| # | Draft says | What is built (`sql/schema.sql`) |
|---|---|---|
| 1 | §6.3 lists `tutor` → `tutoring_session` and `subject` → `tutoring_session` Restrict rules | There are no direct foreign keys. A session refers to its qualification through the composite FK (`tutor_id`, `subject_id`) → `tutor_subject`, with ON DELETE RESTRICT, so tutor and subject are protected through that pair. The logical ERD already shows it this way. |
| 2 | §9.1: other rate rows "are not deleted while sessions fall in their period", implying unused rates may be deleted | **No rate row is ever deleted** (`student_rate_no_delete`, test R18). A mistyped rate is corrected in place, and the audit log keeps the before and after. |
| 3 | §6.4: "two deliberate points" | There are three (reschedule from-slot, billed rate, `max_participants`). The full functional-dependency argument, 1NF → BCNF, is in [DESIGN_RATIONALE §3](docs/DESIGN_RATIONALE.md). |
| 4 | §10 and AMB-13: audit mechanism "deferred to physical design" | **Database triggers** (`audit_row_change`) on `student`, `guardian`, `student_guardian`, `tutor_subject`, `student_rate`, `tutoring_session`, `session_participant`, `session_reschedule`, `progress_note` and `legacy_exclusion`, and from revision 5 `tutor`, `subject` and `staff_user` (§17.6): every table except `audit_log` itself. A change without `brightpath.staff_user_id` is refused. `audit_log` refuses UPDATE, DELETE and TRUNCATE. |
| 5 | AMB-10: notes need "the same … audit as everything else" | True from revision 3: `progress_note_audit` was added. Notes may be corrected; every change is recorded. |
| 6 | §13 TBDs | DR-07: CHECK constraints. DR-09: capacity trigger under a row lock. DR-13 and HR-08: the triggers in row 4. HR-03/04 chain consistency: `session_reschedule_rules` and `session_reschedule_apply`. FR rows, DAO entities: `student` and `tutor`. |
| 7 | §14.2 item 14: DAO entities "to be confirmed" | `student` and `tutor`, implemented in `src/main/java`. |
| 8 | AMB-22: emails "stored lowercase" | The schema enforces case-insensitive uniqueness (`guardian_email_unique` on `lower(email)`). The seed lowercases legacy emails; new entries keep the case typed. |
| 9 | Q3 wording: the glossary and §14.2 item 5 count withdrawals; the AMB-07 entry mentions only cancellations | The implemented rule: **missed = no-show, withdrawal, or any cancellation; reschedules are not missed.** AMB-07 decides only which cancellations count (all, for now). |
| 10 | §4.1 lists the tutor qualification as an entity; the conceptual ERD showed TUTOR–SUBJECT as a relationship | It is the associative entity `tutor_subject`, carrying `qualification_status`, `confirmed_by` and `confirmed_at` (logical ERD and schema). **Revision 4 redraws the conceptual ERD to match:** TUTOR **holds** TUTOR_QUALIFICATION, which **is covered by** SUBJECT (each qualification: exactly one tutor and one subject; a tutor or subject: zero or more). It is an entity because it has its own facts (status, who confirmed it and when) and because sessions depend on it. SESSION keeps its lines to TUTOR and SUBJECT; the rule that the pair must be a qualification is the composite foreign key in the logical ERD. Staff confirmation stays out of the conceptual diagram, as §5 says. |
| 11 | Rules not in the draft | Built and documented in [DDL_DESIGN §10](docs/DDL_DESIGN.md): only SCHEDULED sessions can be rescheduled; a session's time changes only through a reschedule; the billed rate of an attended participation cannot change; a participant can be deleted only while BOOKED in a SCHEDULED session. |
| 12 | AMB-02: session 40 "rejected and documented" | The source row is kept unchanged in a new table, `legacy_exclusion` (source file, key, the raw row as JSON, reason, who and when), so the manager can decide on it from the database. |
| 13 | §4.1 (SessionStatusHistory rejected): status has "only two possible transitions" | More are allowed: a CANCELLED session can be brought back to SCHEDULED if its slot is still free (DDL_DESIGN U3), and a HELD session can be changed back while no attendance is recorded, to correct a mistake. Bringing a session back must clear its cancellation details (`tutoring_session_cancellation_check`), so who cancelled it and why survive only in the audit log, which records every status change. That still covers what a status-history table would hold, so the entity stays rejected. |
| 14 | §6.7 and DR-17: only CONFIRMED qualifications can be booked | True, with one exception for loading old data (AMB-01): a change made with `brightpath.legacy_import = 'on'` may use an UNVERIFIED pair. From revision 4 the exception applies only when the staff user making the change has role SYSTEM (the seed's `legacy.import` user). A change attributed to any other user is refused even with the setting on (test R59). The staff user is whatever the client sets in `brightpath.staff_user_id`, so this guards against mistakes by trusted clients, not against a client that claims to be the import user; that needs database login roles (DDL_DESIGN U6). Existing databases get this from `sql/upgrade_legacy_import_guard.sql`. |
| 15 | AMB-21 and §11: a student may be booked into two overlapping sessions; "not enforced in the database" | Enforced from revision 5 (§17.6). A student cannot be in two active sessions whose slots overlap, whichever tutor teaches them. |

### 17.3 Status of §14.2

Every decision below is **adopted (built and tested), awaiting the manager's confirmation**. The same status is used in [DDL_DESIGN §13](docs/DDL_DESIGN.md) and [BUSINESS_QUESTIONS_RESULTS.md](docs/BUSINESS_QUESTIONS_RESULTS.md).

- **A different answer would change a business result:**
  - AMB-01 / 28 (which UNVERIFIED pairs are real);
  - AMB-02 (session 39 or 40);
  - AMB-03 (opening-rate date);
  - AMB-04 (rate for a rescheduled session; Q4 now shows the rate in force on every date in the history, including GHS 50 on the original booking date);
  - AMB-06 / 07 (Q3 definition);
  - AMB-15 / 18 (group pricing, no-shows not billed);
  - AMB-17 (a no-show is not a delivered session; Q1).

  The effect of each different answer is listed in [BUSINESS_QUESTIONS_RESULTS.md](docs/BUSINESS_QUESTIONS_RESULTS.md).
- **A different answer would change a rule or the structure, not today's results:** AMB-08 (several guardians per student), AMB-10 (notes on the participation), AMB-11 (only SCHEDULED and HELD block a slot), AMB-13 (audited actors), AMB-16 (no deletes where history exists), AMB-30 (a withdrawal frees a place). What each would change is listed in DDL_DESIGN §13.
- **Decided, no business input needed:** item 14 (the DAO entities, `student` and `tutor`).

### 17.4 Added in revision 3

- **`legacy_exclusion`** (row 12 above): an entity outside the business model, holding source rows the migration did not load. Audited. From revision 5 it is drawn in the logical ERD (§7) with its one link, `staff_user` *excludes* `legacy_exclusion` (`excluded_by`), and the unique pair (`source_file`, `source_key`) marked **UK1**. It stays out of the conceptual ERD: it records the migration, not a business concept, and no business question uses it. It is listed in [DDL_DESIGN §14](docs/DDL_DESIGN.md).
- **`monthly_tutor_summary`** view: one row per tutor per month with sessions and hours delivered, attendance, cancellations, unrecorded sessions and revenue, using the Q1 and Q2 rules. It is the improvement beyond the brief ([DESIGN_RATIONALE §6](docs/DESIGN_RATIONALE.md)).

### 17.5 Added in revision 4

- **Names may not be blank.** `student.full_name` and `tutor.full_name` were NOT NULL only, so an empty or whitespace-only name could be stored. Both now have a CHECK (`student_full_name_not_blank`, `tutor_full_name_not_blank`) that refuses a name made only of spaces, tabs or line breaks. Existing databases get it from `sql/upgrade_nonblank_names.sql`, which changes no rows.

### 17.6 Added in revision 5

- **A student cannot be double-booked (AMB-21 revised).** The draft left this to the application, because a participation row does not hold the session's time. With group sessions a student could be booked into two overlapping sessions with different tutors. Triggers now refuse it: on booking or re-activating a participant (`session_participant_no_overlap`), and on moving, restoring or re-timing a session (`tutoring_session_no_student_overlap`). Both call `student_no_overlap`, which compares the same half-open slots as the tutor rule (§6.8), ignores withdrawn participants and cancelled sessions, and locks the student row so two simultaneous bookings for one student cannot both pass. Existing databases get it from `sql/upgrade_student_no_overlap.sql`; production had no student overlaps, so no row changed. Tests A17 and R60–R62.
- **Every table is audited.** `tutor`, `subject` and `staff_user` now have the standard audit trigger, so a renamed tutor, a renamed subject or a new staff user is recorded with who and when. The first staff user records its own creation. Existing databases get it from `sql/upgrade_audit_reference_tables.sql`. Test A18.
- **`legacy_exclusion` is drawn in the logical ERD** (§17.4).
- **No blank names anywhere.** Guardian, subject and staff user names (and staff usernames) now refuse empty or whitespace-only values, like student and tutor names (§17.5). Existing databases get it from `sql/upgrade_nonblank_reference_names.sql`. Tests R63–R66.
- **Retired students and tutors take no new bookings.** The draft retires records with `is_active` (AMB-16) but never said what that stops. Now an inactive student cannot be booked and an inactive tutor cannot be given a session. Their existing sessions are kept (DDL_DESIGN, "Only active students and tutors take new bookings"). Tests A19 and R67–R70.
- **The acting staff user is trusted, not authenticated.** The audit actor and the legacy-import exception read `brightpath.staff_user_id`, which the client sets (§17.2 row 14). Binding staff users to database login roles is left open (DDL_DESIGN U6).
