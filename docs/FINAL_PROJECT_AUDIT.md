# Bright Path Tutoring Centre — Final Project Audit

**Audit date:** 2026-12-11.

**Repository:** `david-karikari/brightpath-tutoring-db`. The audit ran on branch `feature/final-audit`, created from `origin/main` at `38688c6`, the merge of PR #8.

**Evidence:** every result below comes from a command run during this audit or from a file read during it. The per-requirement detail is in [REQUIREMENTS_TRACEABILITY.md](REQUIREMENTS_TRACEABILITY.md).

## 1. Project overview

The centre's records are three CSV exports. They repeat data, overwrite rate history and contain a double-booked tutor.

The project replaces them with a PostgreSQL database, schema `brightpath`, that:
- refuses a double-booked tutor;
- keeps rate, reschedule and audit history permanently;
- bills each session at the rate in force on its date;
- answers the five business questions in `BUSINESS_QUESTIONS.md`.

It also includes:
- a JDBC data-access layer for students and tutors, with a runnable demo and JUnit tests;
- a measured performance analysis.

## 2. Implemented deliverables

| Deliverable | Files |
|---|---|
| Model, ERDs, ambiguity log | `MODEL.md`, `docs/erd/conceptual-erd.svg`, `docs/erd/logical-erd.svg` |
| Design rationale and improvement beyond the brief | `docs/DESIGN_RATIONALE.md` |
| Existing-system assessment | `docs/EXISTING_SYSTEM_ASSESSMENT.md`, `investigation/sql/*.sql`, `investigation/results/*.out.txt` |
| Schema | `sql/schema.sql`, `docs/DDL_DESIGN.md`, `sql/tests/validate_schema.sql`, `sql/tests/validate_schema_rejections.sql` |
| Seed | `sql/seed.sql`, `docs/SEED_DATA.md`, `sql/tests/validate_seed.sql` |
| Business questions | `sql/business_questions.sql`, `docs/BUSINESS_QUESTIONS_RESULTS.md` |
| JDBC layer | `src/main/java/com/brightpath/**`, `pom.xml`, `mvnw`, `config/*.example`, `docs/JDBC_IMPLEMENTATION.md` |
| Tests | `src/test/java/com/brightpath/**`, `sql/tests/create_test_database.sql`, `docs/TESTING.md` |
| Performance | `docs/PERFORMANCE_ANALYSIS.md`, `sql/performance_indexes.sql`, `sql/performance/*.sql` |

## 3. Requirement traceability summary

| Area | Complete | Partial | Not Complete | Blocked |
|---|---|---|---|---|
| Database design (D1–D11) | 11 | 0 | 0 | 0 |
| PostgreSQL (P1–P9) | 8 | 1: P7, Q4 lacks the original-date rate | 0 | 0 |
| Java (J1–J8) | 8 | 0 | 0 | 0 |
| Performance (F1–F4) | 4 | 0 | 0 | 0 |
| Repository and documentation (R1–R7) | 5 | 0 | 0 | 2: R6, submission; R7, rubric not available |

**R2 and R5** (the design rationale and the README) are complete only once the audit changes are committed.

**The lab brief and rubric were not available.** The audit used the README's "What you hand in" list, `BUSINESS_QUESTIONS.md` and the areas named in the audit instructions.

## 4. Database design and implementation findings

**Verified on `brightpath_tutoring` (PostgreSQL 18.7):**
- **Tables and rows:**

  | Table | Rows |
  |---|---|
  | staff_user | 2 |
  | tutor | 4 |
  | subject | 4 |
  | tutor_subject | 13 |
  | student | 7 |
  | guardian | 7 |
  | student_guardian | 7 |
  | student_rate | 9 |
  | tutoring_session | 38 |
  | session_participant | 38 |
  | session_reschedule | 2 |
  | progress_note | 20 |
  | audit_log | 152 |

- **Constraints:** 13 primary keys, 18 foreign keys, 5 unique, 21 check and 1 exclusion (`tutoring_session_no_tutor_overlap`).
- **Other objects:** 34 indexes, 23 non-internal triggers, 10 functions.
- **Referential actions:** 16 foreign keys RESTRICT and 2 CASCADE. Both cascades are on the link table `student_guardian`, as MODEL.md §6.3 specifies.

**Rules checked in rolled-back transactions on `brightpath_tutoring`:**
- **Double booking:** an overlapping session for tutor 1 (16:30 against an existing 16:00–17:00 session) was refused by the exclusion constraint.
- **Permanent history:** each of these was refused by a trigger:
  - `DELETE` on `audit_log`: "the audit log cannot be changed";
  - `DELETE` on `student_rate`: "rates are never deleted";
  - `DELETE` on `tutoring_session`: "sessions are cancelled, never deleted".
- **Historical billing:** all 32 billed participations carry the rate in force on the session's local date.

**SQL validation suites:**

| Suite | Fresh build | `brightpath_tutoring` |
|---|---|---|
| `validate_schema.sql` (rolled back) | All 15 values as expected | All 15 values as expected |
| `validate_schema_rejections.sql` | 55 of 55 refused | 55 of 55 refused |
| `validate_seed.sql` | 38 of 38 PASS | 37 PASS, 1 FAIL (explained below) |

**The `validate_seed.sql` FAIL on `brightpath_tutoring`:** check 36 expects every audit entry to come from the import, and finds 28 from earlier Java demo runs under `centre.manager`. The audit log is append-only by design, so this is the database's history, not a defect. The fresh build shows the seed itself is correct.

**Consistency confirmed** between MODEL.md, both ERDs, the DDL and the Java code:
- **Tables and keys:** table names, columns, keys and nullability.
- **Referential actions** (MODEL §6.3).
- **Group-session rules** (capacity; a withdrawal frees a place; pricing per participant).
- **Progress-note storage** (AMB-10).
- **Attendance definitions:** "completed" means HELD with at least one attended student; "missed" means a no-show, a withdrawal or any cancellation; a reschedule is not counted.
- **Accra local dates** throughout.

## 5. SQL business-question results

`psql -f sql/business_questions.sql` on `brightpath_tutoring` exited 0. Its output is byte-identical to the output recorded before the performance work.

| Question | Result |
|---|---|
| Q1 Sessions delivered per tutor, February 2025 | Mr Adjei 13, Mr Tetteh 12, Ms Bonsu 7, Ms Owusu 0. The outer join keeps Ms Owusu. |
| Q2 Revenue by subject | English GHS 700.00 (11 participations), Science 620.00 (9), French 440.00 (7), Maths 340.00 (5); total 2,100.00 |
| Q3 Students slipping | Selorm Agbeko: 9 bookings, 2 no-shows, 2 cancellations with unknown party (4 missed, `slipping = t`). Every other student has 0 or 1. |
| Q4 Abena Osei's Science session | Booked for 2025-02-12 18:00, moved to 02-13 18:00, then to 02-19 18:00. HELD, attended, billed GHS 60.00 at the rate effective 2025-02-15. Charge 60.00. |
| Q5 Kojo Mensah's rate on 2025-02-10 | GHS 60.00, in force from 2025-02-01; the next change is GHS 70.00 from 2025-02-15 |

**Checks V1–V5:**
- 0 sessions outside February;
- 0 HELD sessions without a participant;
- 0 attended participations without a rate;
- 0 rates not in force on the session date;
- billed revenue GHS 2,100.00, against 2,150.00 if current rates had been used.

**Open points about these queries:**
- **Notes in the SQL file (resolved).** Each question now has a `-- Note:` line stating its rule. The output is unchanged (P5).
- **Q4 leaves out the original-date rate.** MODEL.md AMB-04 promises that Q4 shows it (GHS 50) for context. The "Originally booked" row hard-codes NULL (`business_questions.sql` lines 141–143), so GHS 50 appears only in the prose of `BUSINESS_QUESTIONS_RESULTS.md` (P7).
- **Q4 and Q5 match students by name.** The business questions name the student, but MODEL.md AMB-25 says "never match on names after import". This is acceptable for a one-off report; an application would pass the `student_id`.
- **Q3 lists all students** with a `slipping` flag rather than only those with two or more misses. This is disclosed in `BUSINESS_QUESTIONS_RESULTS.md`.

## 6. JDBC and DAO findings

- **Structure:**
  - **Interfaces:** `CrudDao`, `StudentDao` and `TutorDao`.
  - **Implementations:** `StudentDaoImpl` and `TutorDaoImpl`, built on `JdbcSupport`.
  - **Connections:** they come from the `ConnectionProvider` interface.
- **SQL injection:** every statement is a constant text block run through `prepareStatement`, 13 calls in all. No SQL is built by concatenation, and nothing uses `createStatement`.
- **Resources:** every connection, statement and result set is closed by try-with-resources.
- **Transactions and errors:**
  - Writes run in one transaction that sets `brightpath.staff_user_id` for the audit triggers.
  - A write that fails is rolled back, and a rollback failure is kept as a suppressed exception.
  - A delete refused because of history (SQLSTATE 23001 or 23503) becomes `RecordInUseException`; everything else becomes `DataAccessException`.
  - There are no broad `catch (Exception)` blocks.
- **Mapping:** the Java fields match the columns. `staff_user_id` is a nullable `Long`, handled with `setNull` and `wasNull`; `is_active` is a non-null boolean.
- **Credentials:**
  - **Where they come from:** settings come from `config/database.properties`, which Git ignores, or from the `BRIGHTPATH_DB_*` environment variables. An empty password lets the driver use pgpass.
  - **Never printed:** `DatabaseConfig.toString()` leaves the password out, and a test (`toStringNeverShowsThePassword`) checks that.
- **Demo:** `BRIGHTPATH_DB_URL=…/brightpath_tutoring_perf_test ./mvnw -q -B compile exec:java` exited 0.
  - It created, read, updated, deactivated and deleted a new student (id 4002) and a new tutor (id 42).
  - It was refused deletes of student 1 and tutor 1, which have history.
  - Its output contains no password.
  - It was pointed at the synthetic database so that `brightpath_tutoring`'s permanent audit log would get no new entries.
- **Maintainability notes, not changed:**
  - **No paging:** `findAll` returns every row. That is 4,000 students in the synthetic database.
  - **A connection per call:** about 70 ms each. Pooling is recommended in PERFORMANCE_ANALYSIS §4.4.

## 7. JUnit execution results

The `mvn` command is not installed on this machine, so the committed Maven wrapper (Maven 3.9.16) was used. The JDK was OpenJDK 25.0.5, building for release 21.

| Command | Exit | Result |
|---|---|---|
| `./mvnw -B clean test` | 0 | 51 tests run, 0 failures, 0 errors, 0 skipped; BUILD SUCCESS |
| `./mvnw -B package` | 0 | 51 unit tests passed; `target/brightpath-jdbc-1.0.0.jar` built; BUILD SUCCESS |
| `./mvnw -B verify` | 0 | 51 unit and 40 integration tests (against `brightpath_tutoring_test`) run, 0 failures; BUILD SUCCESS |

## 8. Performance findings

`docs/PERFORMANCE_ANALYSIS.md` uses `EXPLAIN (ANALYZE, BUFFERS)` evidence on the real data and on a separate, labelled synthetic database (`brightpath_tutoring_perf_test`, 83,540 sessions).

- **Findings:** there is no SQL bottleneck at the real size. The missing planner statistics and the full scan on student-name lookups were fixed by `student_full_name_idx` and `ANALYZE`.
- **Larger cost outside SQL:** a new connection per DAO call costs about 70 ms. It is recommended for a fix, not changed.
- **Corrected during this audit:** two recommendations contradicted the approved design.
  - **History:** it suggested archiving or partitioning history, but MODEL.md AMB-16 and DR-13 keep history permanently. Partitioning `tutoring_session` would also weaken the exclusion constraint.
  - **Indexes:** it suggested possibly removing a foreign-key index that DDL_DESIGN §4.2 requires.

  The recommendations now fit the design.

## 9. Security and maintainability findings

**Secrets and generated files:**
- **Secrets:** none committed in any revision. The only non-empty `password=` values in history are test fixtures (`file_password`). `config/database.properties` and `config/database-test.properties` were never committed.
- **Generated files:** no `.class` or `.jar` files, `target/`, `.idea/`, dumps or logs have ever been tracked.
- **`.gitignore`:** covers `target/`, `.idea/`, `.vscode/` and both local configuration files.

**History protection:**
- Deletes on rates, sessions, reschedules and the audit log are blocked by triggers.
- The only cascades are on `student_guardian`, and a student with history cannot be deleted in the first place.

**Dependencies:**
- **Compile scope:** the PostgreSQL driver.
- **Test scope:** JUnit and Mockito.
- **Build plugins:** compiler, exec, dependency (the Mockito agent), JaCoCo, Surefire and Failsafe.
- Nothing unused was found.

**Known limits** (DDL_DESIGN §11):
- a superuser can disable triggers; an application role is not yet created;
- `tutor`, `subject`, `staff_user` and `progress_note` are not audited.

**Defects corrected during the audit:**

| File | Defect | Fix | Evidence |
|---|---|---|---|
| `investigation/sql/load_raw_csv.sql` line 3 | `DROP SCHEMA raw_brightpath CASCADE;` without `IF EXISTS`, so the documented build failed on an empty database under `ON_ERROR_STOP`. The `IF EXISTS` was lost in commit `1861df6`. | `DROP SCHEMA IF EXISTS …` | Empty database: `load_raw_csv`, `schema` and `seed` exit 0; a second load exits 0; `validate_seed` 38 of 38; business output identical |
| `README.md` | Still the unchanged starter text: no project build, run or test steps | Added a project section above the starter text, which is kept unchanged | The commands it lists are the ones run in this audit |
| `docs/PERFORMANCE_ANALYSIS.md` | Recommendations contradicted the design (§8). The fresh-build claim left out the failure above. "About 2.5 ms" changed to "2.2–2.5 ms". | Corrected | — |
| `docs/DDL_DESIGN.md` | Said there were no helper functions (`session_slot` is one). Said the applied-rate index served Q5 (it serves Q2). Said volume was untested. | Corrected | — |
| `docs/SEED_DATA.md` | Opening-rate date placed in "step 6"; it is step 5 | Corrected | — |
| `docs/EXISTING_SYSTEM_ASSESSMENT.md` | Said `\copy` was removed; `load_raw_csv.sql` still uses it | Corrected | — |
| `docs/JDBC_IMPLEMENTATION.md` | Said `tutoring_session` references `tutor`; it references `tutor_subject` | Corrected | — |

None of these changes affects application behaviour, schema objects or business results.

## 10. Git and repository status

- **Feature branches:** all eight are merged into `origin/main` through PRs #1–#8. `git branch -a --no-merged origin/main` lists nothing.
- **Commits:** subjects follow `type: summary` (`docs:`, `feat:`, `refactor:`, `test:`, `perf:`). None carries an AI-attribution trailer.
- **MODEL.md and the ERDs:** committed once, in `c7e2c39`, before the schema, and not modified since.
- **Local `main`:** 14 commits behind `origin/main`. It is not used, but run `git pull` on it before any local work.
- **Line endings:** there is no `.gitattributes`. Git warns on LF/CRLF conversion; this is harmless.
- **Uncommitted on `feature/final-audit`:**
  - **Modified:** `README.md`, `investigation/sql/load_raw_csv.sql`, `docs/DDL_DESIGN.md`, `docs/EXISTING_SYSTEM_ASSESSMENT.md`, `docs/JDBC_IMPLEMENTATION.md`, `docs/PERFORMANCE_ANALYSIS.md`, `docs/SEED_DATA.md`.
  - **Also modified after the audit:** `sql/business_questions.sql` (comment lines only).
  - **New:** `docs/REQUIREMENTS_TRACEABILITY.md`, `docs/FINAL_PROJECT_AUDIT.md`, `docs/DESIGN_RATIONALE.md`. `docs/SUBMISSION_CHECKLIST.md` is a local working list, ignored by Git.
- **Nothing staged, committed or pushed by the audit.**

**Local databases** (not part of the repository):
- `brightpath_tutoring` (real data);
- `brightpath_tutoring_test` (JUnit);
- `brightpath_tutoring_perf_test` (synthetic).

## 11. Outstanding issues and limitations

**Decisions for the project owner:**

| # | Issue | Evidence | Recommendation |
|---|---|---|---|
| I-1 | **Resolved:** design rationale and "one improvement beyond the brief" (deliverable H5) | `docs/DESIGN_RATIONALE.md`, written after the audit at the owner's request | The improvement named is "History that cannot be skipped or erased". Review its wording before submission. |
| I-2 | **Resolved:** one-line note per question | A `-- Note:` line under each header in `sql/business_questions.sql`, added at the owner's request | Output rerun on Prod and byte-identical. |
| I-3 | **AMB-06/07 status recorded inconsistently** | MODEL.md §14.2 (lines 908, 914) and DDL_DESIGN §13 / SEED_DATA §10 say awaiting confirmation; BUSINESS_QUESTIONS_RESULTS lines 93 and 102 say "approved" | Confirm which is true. Then align either MODEL.md §14 or BUSINESS_QUESTIONS_RESULTS. MODEL.md was not changed without approval. |
| I-4 | **Q4 does not show the original-date rate** | AMB-04 promises GHS 50 in the output; `business_questions.sql` lines 141–143 put NULL | Either show the rate in force on 2025-02-12 on the "Originally booked" row, or record that the prose note meets AMB-04. Changing the query changes Q4's output. |
| I-5 | **MODEL.md is still headed "Draft for Review"** | Line 1; §13 still says TBD; §14.2 #14 (DAO entities) still says "to be confirmed"; "Pending AMB-…" at lines 462, 467, 513 | A dated revision-log entry recording what was confirmed. It needs your approval, because MODEL.md is the approved model. |
| I-6 | **Ambiguities still open:** AMB-01/28, AMB-02 (session 39 kept, 40 rejected), AMB-03 (opening rates 2025-02-01) | MODEL.md §14.2; SEED_DATA §10 | Disclosed. Confirmation needs the centre. |

**Limitations:**
- The rubric was not available for this audit.
- The performance results come from small real data and synthetic data on one machine.
- Seed check 36 fails permanently on a database where the demo has run.
- `DDL_DESIGN.md` still refers to the "seed-data branch" in two places; this is cosmetic.
- MODEL.md line 486 implies some rates could be deleted, while AMB-16 and the schema forbid deleting any rate.

## 12. Submission readiness

**The project is not yet ready for submission.**

**What is ready:** the technical work is complete and verified.
- The schema, the rules and the seed are correct from a clean build.
- All five questions are answered correctly.
- The Java layer meets every H4 condition, and all 91 tests pass.
- No secrets or generated files are in Git.

**What stops submission:**
1. **Uncommitted work:** the audit's corrections, the README, the design rationale, the SQL notes and these documents are not committed or merged.
2. **Not submitted:** the repository URL exists, but nothing has been submitted and reviewer access is unconfirmed.

I-1 and I-2 (the design rationale and the SQL notes) were completed after the audit.

**After that:** once the changes are committed and merged, and I-3 to I-5 are settled or disclosed in the submission, the project is ready.
