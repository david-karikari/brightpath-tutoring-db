# Bright Path Tutoring Centre: Database Fundamentals Lab

A PostgreSQL database for Bright Path Tutoring Centre, migrated from the supplied CSV exports. It comes with:
- the SQL answers to the five business questions;
- a JDBC data-access layer for students and tutors, with JUnit tests;
- a performance analysis.

The original starter material is kept unchanged below ([Lab starter material](#lab-starter-material)).

## Where to find each deliverable

| Deliverable | Files |
|---|---|
| Data model: conceptual and logical ERDs, ambiguity log, normalisation, history and audit strategy | [`MODEL.md`](MODEL.md), [`docs/erd/conceptual-erd.svg`](docs/erd/conceptual-erd.svg), [`docs/erd/logical-erd.svg`](docs/erd/logical-erd.svg) |
| Assessment of the existing records | [`docs/EXISTING_SYSTEM_ASSESSMENT.md`](docs/EXISTING_SYSTEM_ASSESSMENT.md), [`investigation/`](investigation) |
| Design rationale and the improvement beyond the brief (the `monthly_tutor_summary` view) | [`docs/DESIGN_RATIONALE.md`](docs/DESIGN_RATIONALE.md) |
| Schema (DDL) | [`sql/schema.sql`](sql/schema.sql), [`docs/DDL_DESIGN.md`](docs/DDL_DESIGN.md) |
| Seed data migrated from the CSVs | [`sql/seed.sql`](sql/seed.sql), [`docs/SEED_DATA.md`](docs/SEED_DATA.md) |
| Business-question SQL and results | [`sql/business_questions.sql`](sql/business_questions.sql), [`docs/BUSINESS_QUESTIONS_RESULTS.md`](docs/BUSINESS_QUESTIONS_RESULTS.md); checks in [`sql/tests/validate_business_questions.sql`](sql/tests/validate_business_questions.sql) |
| JDBC data-access layer and demo | [`src/main/java`](src/main/java), [`docs/JDBC_IMPLEMENTATION.md`](docs/JDBC_IMPLEMENTATION.md) |
| Tests | [`src/test/java`](src/test/java), [`sql/tests/`](sql/tests), [`docs/TESTING.md`](docs/TESTING.md) |
| Performance analysis | [`docs/PERFORMANCE_ANALYSIS.md`](docs/PERFORMANCE_ANALYSIS.md), [`sql/performance_indexes.sql`](sql/performance_indexes.sql), [`sql/performance/`](sql/performance) |

## Building the database

**Requirements:** PostgreSQL 17 or later, with `psql` on the PATH. The commands below connect as `postgres` on `localhost:5432`.

**Passwords:** no password is stored in this repository. Supply yours through psql's prompt or your pgpass file.

Run each command from the project folder:

```powershell
psql -h localhost -U postgres -d postgres -c "CREATE DATABASE brightpath_tutoring"
```

```powershell
psql -h localhost -U postgres -d brightpath_tutoring -v ON_ERROR_STOP=1 -f investigation/sql/load_raw_csv.sql
```

```powershell
psql -h localhost -U postgres -d brightpath_tutoring -v ON_ERROR_STOP=1 -f sql/schema.sql
```

```powershell
psql -h localhost -U postgres -d brightpath_tutoring -v ON_ERROR_STOP=1 -f sql/seed.sql
```

What the steps do:
1. **Load the CSVs.** `load_raw_csv.sql` copies the three CSV files, unchanged, into a staging schema, `raw_brightpath`.
2. **Create the schema.** `schema.sql` creates schema `brightpath`. It includes the double-booking exclusion constraint and the triggers that protect history.
3. **Migrate the data.** `seed.sql` migrates the data into `brightpath`.

Then check the build and answer the questions:

```powershell
psql -h localhost -U postgres -d brightpath_tutoring -f sql/tests/validate_seed.sql
```

```powershell
psql -h localhost -U postgres -d brightpath_tutoring -v ON_ERROR_STOP=1 -f sql/tests/validate_schema.sql
```

```powershell
psql -h localhost -U postgres -d brightpath_tutoring -f sql/tests/validate_schema_rejections.sql
```

```powershell
psql -h localhost -U postgres -d brightpath_tutoring -f sql/business_questions.sql
```

```powershell
psql -h localhost -U postgres -d brightpath_tutoring -f sql/tests/validate_business_questions.sql
```

What to expect:
- **`validate_schema.sql`:** ends with `18 of 18 checks passed`. A result that differs from its expected value stops the file with an error naming the test (constraint `result_matches_expected`).
- **`validate_seed.sql`:** every row should say PASS.
  - Run it straight after the seed. Check 36 expects every audit entry to come from the import.
  - Each run of the Java demo adds twelve permanent audit entries, and the audit log cannot be edited. Check 36 then reports FAIL.
  - Check 40 expects every progress note to have an audit entry. On a database built before the notes audit and then upgraded with `sql/upgrade_reporting_and_audit.sql`, it reports FAIL for the 20 notes loaded earlier.
- **`validate_schema_rejections.sql`:** every one of its 66 invalid changes should end in the error named in the file.
- **`business_questions.sql`:** prints the answers recorded in `docs/BUSINESS_QUESTIONS_RESULTS.md`.
- **`validate_business_questions.sql`:** checks V1–V8 on the data behind the answers; each check states its expected result, and V6–V8 print PASS or FAIL.

**Existing database:** a new build already includes everything below. For a database built earlier, apply once:
- [`sql/performance_indexes.sql`](sql/performance_indexes.sql) if it was built before the performance work;
- [`sql/upgrade_reporting_and_audit.sql`](sql/upgrade_reporting_and_audit.sql) if it was built before the `monthly_tutor_summary` view existed. It adds the view, the `legacy_exclusion` table and the progress-note audit. It is safe to run more than once;
- [`sql/upgrade_nonblank_names.sql`](sql/upgrade_nonblank_names.sql) if it was built before blank student and tutor names were refused. It first lists any blank names (expected: none) and changes no rows; if one exists, the constraint is not added and the name must be corrected first. It is safe to run more than once;
- [`sql/upgrade_legacy_import_guard.sql`](sql/upgrade_legacy_import_guard.sql) if it was built before the legacy-import exception was limited to the SYSTEM import user. It replaces one trigger function, changes no rows, and is safe to run more than once;
- [`sql/upgrade_student_no_overlap.sql`](sql/upgrade_student_no_overlap.sql) if it was built before a student's overlapping bookings were refused. It first lists any student booked into two overlapping active sessions (expected: none), then adds the check. It changes no rows and is safe to run more than once;
- [`sql/upgrade_audit_reference_tables.sql`](sql/upgrade_audit_reference_tables.sql) if it was built before `tutor`, `subject` and `staff_user` were audited. It adds three audit triggers, changes no rows, and is safe to run more than once;
- [`sql/upgrade_nonblank_reference_names.sql`](sql/upgrade_nonblank_reference_names.sql) if it was built before blank guardian, subject and staff user names were refused. It first lists any blank names (expected: none) and changes no rows; if one exists, the constraints are not added and the name must be corrected first. It is safe to run more than once.

**Monthly report:** `SELECT * FROM brightpath.monthly_tutor_summary ORDER BY month, revenue_ghs DESC;` gives sessions, hours, attendance and revenue per tutor per month. The Java demo prints February 2025 through `MonthlyTutorSummaryDao`.

## Running the Java demo and tests

**Requirements:** JDK 21 or later. Maven is not needed, because the wrapper (`mvnw`) downloads it.

1. Create your local configuration:

   ```powershell
   Copy-Item config/database.properties.example config/database.properties
   ```

   - `config/database.properties` is ignored by Git.
   - Leave `db.password` empty to use your pgpass file, or set `BRIGHTPATH_DB_PASSWORD` in the environment.

2. Run the demo:

   ```powershell
   ./mvnw compile exec:java
   ```

   It creates, reads, updates, deactivates and deletes a new student and a new tutor. It then shows the database refusing to delete records that have history.

3. **Tests:** to run them, create the test database first (see [`docs/TESTING.md`](docs/TESTING.md)):

   ```powershell
   ./mvnw clean verify
   ```

   This runs the unit tests and the database integration tests.

---

## Lab starter material

Starter materials for the **Database Fundamentals** applied lab. Read the lab brief
alongside these files; it explains the business and how your work is assessed.
There is no starter code: you design and build the database from the brief.

## What you are given

- `data/sessions.csv`, `data/rate_changes.csv`, `data/tutors.csv`: today's records.
- `BUSINESS_QUESTIONS.md`: the questions your database and SQL must answer, and the
  rule it must enforce. Your schema and queries are checked against it.

The files are exports from how the business keeps its records today. They are messy
on purpose. Read them before you design anything: they show what goes wrong when the
data lives this way.

## Setting up PostgreSQL

The lab uses **PostgreSQL**. The quickest setup is Docker:

```bash
docker run --name labdb -e POSTGRES_PASSWORD=lab -p 5432:5432 -d postgres:17
```

Then connect with any client (psql, IntelliJ's database tool, DBeaver) to
`localhost:5432`, user `postgres`, password `lab`. Load the CSV files with your
client's import tool or with `\copy` in psql.

## What you hand in

See the lab brief for the full list. In short:

1. **MODEL.md**, committed before you write any schema: your draft ERD and your
   ambiguity log. Your reviewer reads it, and when it was committed, in the live review.
2. Your schema (DDL) and seed-data scripts. Your constraints must make a double-booked tutor impossible.
3. Your SQL answers to every question in `BUSINESS_QUESTIONS.md`, each with a one-line note.
4. A Java data-access layer over JDBC for two of your entities, with full create, read,
   update and delete and a small runnable demo. Every query must use parameters: never
   build SQL by pasting values into a string.
5. Your design rationale and one improvement beyond the brief.
