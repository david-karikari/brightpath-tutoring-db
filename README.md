# Bright Path Tutoring Centre: Database Fundamentals Lab

A PostgreSQL database for Bright Path Tutoring Centre, migrated from the supplied CSV exports. It comes with:
- the SQL answers to the five business questions;
- a JDBC data-access layer for students and tutors, with JUnit tests;
- a performance analysis.

The original starter README is kept unchanged in [`docs/LAB_STARTER.md`](docs/LAB_STARTER.md).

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

**Passwords:** no password is stored in this repository. Supply yours through psql's prompt or your pgpass file. If you used the lab's suggested Docker container ([`docs/LAB_STARTER.md`](docs/LAB_STARTER.md)), the password is the one you gave it (`lab` in the brief); the commands are the same.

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
- **`validate_seed.sql`:** every row should say PASS (40 of 40), also after the Java demo has run and on an upgraded database.
  - Check 36 looks only at the audit entries written by the seed's own transaction, so later changes by other staff users don't affect it.
  - Check 40 requires an audit entry for every progress note. The 20 migrated notes are excused only on a database seeded before the notes audit existed, where the audit could not have recorded them.
- **`validate_schema_rejections.sql`:** every one of its 66 invalid changes should end in the error named in the file.
- **`business_questions.sql`:** prints the answers recorded in `docs/BUSINESS_QUESTIONS_RESULTS.md`.
- **`validate_business_questions.sql`:** checks V1–V8 on the data behind the answers; each check states its expected result, and V6–V8 print PASS or FAIL.

**Existing database:** a new build already includes everything. To bring a database built earlier up to date, run one file:

```powershell
psql -h localhost -U postgres -d brightpath_tutoring -v ON_ERROR_STOP=1 -f sql/upgrade.sql
```

- It runs every upgrade script in [`sql/`](sql) in the order they were written. Each is safe to run more than once and changes no business rows, so the file works on a database of any age; on a new build it changes nothing.
- Scripts that add a rule first list any rows that would break it (expected: none). If one exists, that rule is not added, the run stops, and the row must be corrected by hand.
- It ends with `Upgrade complete: 21 of 21 objects present`. Then run the checks above.
- An upgraded database and a new build give identical schemas (`pg_dump -s`), checked from the oldest committed schema.

**Monthly report:** `SELECT * FROM brightpath.monthly_tutor_summary ORDER BY month, revenue_ghs DESC;` gives sessions, hours, attendance and revenue per tutor per month. The Java demo prints February 2025 through `MonthlyTutorSummaryDao`.

## Running the Java demo and tests

**Requirements:** JDK 21 or later. Maven is not needed: the Maven wrapper is committed (`mvnw`, `mvnw.cmd`, `.mvn/wrapper/maven-wrapper.properties`, wrapper 3.3.4). On its first run it downloads Maven 3.9.16 from Maven Central, so that run needs internet access; later runs use the cached copy.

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

3. **Tests:** the integration tests use a separate, empty database, `brightpath_tutoring_test`. Create it (the script drops and rebuilds only that database) and its configuration:

   ```powershell
   psql -h localhost -U postgres -d postgres -v ON_ERROR_STOP=1 -f sql/tests/create_test_database.sql
   ```

   ```powershell
   Copy-Item config/database-test.properties.example config/database-test.properties
   ```

   Then run every test:

   ```powershell
   ./mvnw clean verify
   ```

   - This runs 71 unit tests and 47 database integration tests.
   - The tests refuse any database whose name does not end in `_test`. Without the test configuration, the integration tests are skipped, not failed.
   - More detail: [`docs/TESTING.md`](docs/TESTING.md).

