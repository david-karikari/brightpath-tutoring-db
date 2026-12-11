# Bright Path Tutoring Centre — Requirements Traceability

**Audit date:** 2026-12-11. **Branch:** `feature/final-audit`, created from `origin/main` at `38688c6`.

## Sources of the requirements

The full lab brief and marking rubric are **not in the repository**, and were not available to this audit. The requirements below come from:
- **README** "What you hand in": items H1–H5 (README.md, "Lab starter material");
- **BUSINESS_QUESTIONS.md:** the rule (BR) and questions Q1–Q5;
- **the areas the final-audit instructions list:** design, PostgreSQL, Java, performance, repository.

If the rubric has criteria beyond these, they have not been checked.

**Status key:**

| Status | Meaning |
|---|---|
| Complete | Verified by inspection or execution on 2026-12-11 |
| Partial | Present, but a part of the requirement is missing or contradicted |
| Not Complete | Required and absent |
| Blocked | Cannot be verified from here |

**Abbreviations used in the tables:**
- **Prod:** the database `brightpath_tutoring`.
- **Fresh build:** a throwaway database built from empty with `load_raw_csv.sql`, `schema.sql` and `seed.sql`, then dropped.

## 1. Database design

| ID | Requirement | Deliverable | Implementation | Verification method | Actual result | Status |
|---|---|---|---|---|---|---|
| D1 | Conceptual ERD | ERD image | `docs/erd/conceptual-erd.svg`; MODEL.md §5 | SVG text labels compared with MODEL.md §4.3 relationships R1–R12 | Entities and relationships match MODEL.md | Complete |
| D2 | Logical ERD | ERD image | `docs/erd/logical-erd.svg`; MODEL.md §7 | Every table, column and key label compared with `sql/schema.sql` | 13 tables; all columns and PK, FK and unique markers match the DDL | Complete |
| D3 | MODEL.md committed before any schema (H1) | Git history | `c7e2c39` (MODEL.md and ERDs); `782adc7` (first `schema.sql`) | `git log --date=iso` | MODEL.md committed 2026-12-11 13:09 and the schema at 14:34. MODEL.md and the ERDs have not been modified since. | Complete |
| D4 | Ambiguity log | Log with decisions | MODEL.md §12: AMB-01 to AMB-30 | Read each entry for evidence, options and a proposed decision | 30 entries, each with evidence, options and a decision. **Their approval status is recorded inconsistently across the docs:** see FINAL_PROJECT_AUDIT.md §11, I-3. | Complete (status issue open) |
| D5 | Normalisation to 3NF | Normalisation notes | MODEL.md §6.4; `student`, `guardian`, `student_guardian`, `tutor_subject` | Read §6.4, then check the DDL removes the repetition the exports show | The repeated student and guardian details and the multi-valued subjects field are split into their own tables. No transitive dependencies are left in the DDL. | Complete |
| D6 | Primary and foreign keys | DDL | `sql/schema.sql` | `pg_constraint` on Prod | 13 primary keys, 18 foreign keys, 5 unique, 21 check, 1 exclusion constraint | Complete |
| D7 | Constraints and referential actions | DDL and MODEL.md §6.3 | `sql/schema.sql` | `confdeltype` and `confupdtype` on Prod; MODEL.md §6.3 | 16 foreign keys RESTRICT and 2 CASCADE, both on `student_guardian`. No update cascades. This matches §6.3. | Complete |
| D8 | Historical rate handling | Rate history | `student_rate`; `session_participant.applied_student_rate_id` and `applied_hourly_rate_ghs`; the `session_participant_rules` trigger | A Prod query comparing each billed rate with the rate in force on the session's date. A delete attempted in a rolled-back transaction. | 32 of 32 billed participations match. `DELETE FROM student_rate` was refused: "rates are never deleted". | Complete |
| D9 | Rescheduling and audit history | History tables and triggers | `session_reschedule` (insert-only), `audit_log` (append-only), 8 `*_audit` triggers | Prod triggers; rolled-back DELETE on `audit_log` and `tutoring_session` | Both refused: "the audit log cannot be changed" and "sessions are cancelled, never deleted". The Q4 history is rebuilt from `session_reschedule`. | Complete |
| D10 | Future group-session support | Model and DDL | `tutoring_session.max_participants`; capacity check in `session_participant_rules`; per-participant rate | MODEL.md §11 against DDL_DESIGN §7 and `schema.sql` | Consistent. The capacity and withdrawal tests in `validate_schema.sql` (rolled back) return their expected values. | Complete |
| D11 | Progress-note storage decision | Decision and table | `progress_note`, with a composite FK to `session_participant`; AMB-10 | MODEL.md AMB-10 against the DDL; 20 rows on Prod; `docs/DESIGN_RATIONALE.md` §2 | Implemented as proposed. The final recommendation (keep the relational table, with reasons and a trigger for revisiting) is in DESIGN_RATIONALE.md. | Complete |

## 2. PostgreSQL implementation

| ID | Requirement | Deliverable | Implementation | Verification method | Actual result | Status |
|---|---|---|---|---|---|---|
| P1 | Schema creation (H2) | DDL script | `sql/schema.sql` | Fresh build with `ON_ERROR_STOP=1` | Exit 0. 34 indexes and 23 triggers on Prod, including `student_full_name_idx`. | Complete |
| P2 | Seed data (H2) | Seed script | `sql/seed.sql`, `investigation/sql/load_raw_csv.sql` | Fresh build, then `sql/tests/validate_seed.sql` | **Fresh build:** 38 of 38 PASS. **Prod:** 37 PASS, 1 FAIL. Check 36 counts 28 audit entries written by earlier Java demo runs, which cannot be removed. **Defect fixed:** `load_raw_csv.sql` failed on an empty database (FINAL_PROJECT_AUDIT.md §9). | Complete |
| P3 | Data-quality investigation | Assessment and SQL | `docs/EXISTING_SYSTEM_ASSESSMENT.md` (DQ-02 to DQ-12), `investigation/sql/*.sql`, `investigation/results/*.out.txt` | Read; checked that the scripts and saved outputs exist | Findings documented with SQL evidence. One statement about `\copy` corrected during the audit. | Complete |
| P4 | SQL answer to every question (H3) | Queries | `sql/business_questions.sql` Q1–Q5 | Run on Prod and compared with the Task 9 baseline output | Exit 0. Output byte-identical. Results are in FINAL_PROJECT_AUDIT.md §5. | Complete |
| P5 | "Each with a one-line note" (H3) | Notes | A `-- Note:` line under each question header in `sql/business_questions.sql` (lines 6, 27, 47, 107, 184) | Read; reran the file on Prod and diffed the output | Each question states its rule. The Q1 note explains "delivered = HELD with at least one student ATTENDED" (MODEL.md §15). Output byte-identical. | Complete |
| P6 | Q1 must include tutors with no sessions (outer join) | Query | Q1: `tutor LEFT JOIN …` | Prod output | Ms Owusu is listed with 0 | Complete |
| P7 | Q4 shows the original-date rate for context (MODEL.md AMB-04, §6.5) | Query output | Q4 "Originally booked" row | Prod output; `business_questions.sql` lines 141–143 | The billed rate (GHS 60 from 2025-02-15) is shown. The original-date rate (GHS 50) is a hard-coded NULL, and appears only in the prose of BUSINESS_QUESTIONS_RESULTS.md. | Partial |
| P8 | No tutor double-booking, enforced by the database (BR) | Constraint | `tutoring_session_no_tutor_overlap` (GiST `EXCLUDE`, statuses SCHEDULED and HELD) | Overlapping insert for tutor 1 on Prod, rolled back | Refused: "conflicting key value violates exclusion constraint". R-series rejections: 55 of 55. | Complete |
| P9 | Historical billing correctness | Rates in Q2, Q4, Q5 | Applied rate stored on the participation; Q2 charges it × minutes / 60 | D8 check; V1–V5 in `business_questions.sql` | 32 of 32 rates correct. The V checks are unchanged. | Complete |

## 3. Java implementation (H4)

| ID | Requirement | Deliverable | Implementation | Verification method | Actual result | Status |
|---|---|---|---|---|---|---|
| J1 | JDBC connection | Configuration and connection | `config/DatabaseConfig`, `DatabaseConnection`, `ConnectionProvider` | Demo run; `DatabaseConfigTest` | Connected to PostgreSQL 18.7 with driver 42.7.15. Settings come from the ignored properties file or environment variables. | Complete |
| J2 | DAO pattern | Interfaces and implementations | `dao/CrudDao`, `StudentDao`, `TutorDao`; `dao/impl/*DaoImpl` | Read | Interfaces separate from JDBC implementations; one connection provider injected | Complete |
| J3 | Two entities with full CRUD | Both DAOs | `StudentDaoImpl`, `TutorDaoImpl`: create, findById, findAll, update, delete (plus deactivate) | Integration tests; demo | Every operation ran against the database. Deleting a record with history is refused with `RecordInUseException`. | Complete |
| J4 | Parameters in every query | PreparedStatement | 13 `prepareStatement` calls; SQL held as text-block constants | grep for concatenated SQL, `createStatement` and `execute("…")` | No SQL is built from values anywhere | Complete |
| J5 | Resource management | try-with-resources | `JdbcSupport.read` and `write`; every statement and result set | Read; grep | Every Connection, PreparedStatement and ResultSet is closed by try-with-resources | Complete |
| J6 | Exception handling | Exception types | `DataAccessException`, `RecordInUseException` (SQLSTATE 23001 and 23503); rollback failures added as suppressed | Read; `JdbcSupportTest` | No `catch (Exception)` or `catch (Throwable)` in `src/` | Complete |
| J7 | Runnable demonstration | `Main` | `app/Main.java`; `./mvnw compile exec:java` | Run against `brightpath_tutoring_perf_test`, so Prod's permanent audit log got no new entries | Exit 0. Create, read, update, deactivate and delete worked. Deleting seeded records was refused. No password in the output. | Complete |
| J8 | JUnit tests | Test suite | `src/test/java` (12 files) | `./mvnw -B clean test`, `package` and `verify` | **Unit:** 51 run, 0 failed. **Integration:** 40 run, 0 failed. `BUILD SUCCESS` each time. | Complete |

## 4. Performance

| ID | Requirement | Deliverable | Implementation | Verification method | Actual result | Status |
|---|---|---|---|---|---|---|
| F1 | Index decisions | Rationale | DDL_DESIGN §4.2; PERFORMANCE_ANALYSIS §4–5; `student_full_name_idx` | Read; index present on Prod | Every index has a stated purpose. Rejected options are documented. | Complete |
| F2 | EXPLAIN ANALYZE evidence | Plans | `sql/performance/explain_queries.sql`; PERFORMANCE_ANALYSIS §2–3 | The file runs; measured figures in the document | Q1–Q5, DAO, trigger and audit queries covered | Complete |
| F3 | Before and after, where measurable | Comparison | PERFORMANCE_ANALYSIS §6 | Read | Uses measured values. States plainly where the differences are noise. | Complete |
| F4 | Performance limitations | Limitations | PERFORMANCE_ANALYSIS §8 | Read | Small real dataset; synthetic data in a separate database. Two recommendations that contradicted the design were corrected during the audit. | Complete |

## 5. Repository and documentation

| ID | Requirement | Deliverable | Implementation | Verification method | Actual result | Status |
|---|---|---|---|---|---|---|
| R1 | Required documents | Documents | MODEL.md, the ERDs, and the documents in `docs/` | File listing; content review | Present. Minor stale statements are listed in FINAL_PROJECT_AUDIT.md §11. | Complete |
| R2 | Design rationale and one improvement beyond the brief (H5) | Rationale and named improvement | `docs/DESIGN_RATIONALE.md`: key decisions (§2) and the improvement "History that cannot be skipped or erased" (§3) | Read; each evidence claim checked against `schema.sql`, the rejection tests and the integration tests | Rationale ties each decision to the data-quality finding behind it. The improvement is named, explained and backed by R17, R18, R25, R27, R40–R43, R52–R55 and the audit's rolled-back delete tests. | Complete (pending commit) |
| R3 | File organisation | Layout | `sql/`, `sql/tests/`, `sql/performance/`, `investigation/`, `docs/`, `src/`, `config/*.example` | `git ls-tree` | Logical layout. No duplicates, drafts or generated files tracked. | Complete |
| R4 | Git branching and commit history | History | Feature branches merged through PRs #1–#8 | `git log`; `git branch -a --no-merged origin/main` | 8 feature branches, all merged. Conventional `type: summary` subjects. No unmerged work. | Complete |
| R5 | README instructions | README | `README.md` | Read; build commands run from empty | It was the unchanged starter text. A project section with build, run and test steps was added during the audit (uncommitted). | Complete (pending commit) |
| R6 | Submission link or repository URL | URL | `origin` = `https://github.com/david-karikari/brightpath-tutoring-db` | `git remote -v` | Repository URL known. Its visibility to reviewers was not checked. Nothing has been submitted. | Blocked (human action) |
| R7 | Lab brief and rubric as the source of truth | — | Not in the repository | Searched the repository and the starter folder | Not available. Rubric-specific criteria are unverified. | Blocked |
