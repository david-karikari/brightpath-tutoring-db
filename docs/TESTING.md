# Bright Path Tutoring Centre — Testing

Automated tests for the JDBC data access layer ([JDBC_IMPLEMENTATION.md](JDBC_IMPLEMENTATION.md)).

The suite has two parts:
- **Unit tests** check the Java logic with no database.
- **Integration tests** run the two DAOs against a real PostgreSQL test database.

The production database `brightpath_tutoring` is never touched.

## 1. Framework and dependencies

All test dependencies are in `test` scope, so none of them end up in the application jar.

| Dependency / plugin | Version | Used for |
|---|---|---|
| JUnit Jupiter (`junit-bom`) | 5.14.5 | Tests, parameterized tests, nested test groups, assumptions |
| Mockito (`mockito-core`, `mockito-junit-jupiter`) | 5.25.0 | Mocking JDBC interfaces in the unit tests only |
| maven-surefire-plugin | 3.5.6 | Runs the unit tests (`*Test`) in `mvn test` |
| maven-failsafe-plugin | 3.5.6 | Runs the integration tests (`*IT`) in `mvn verify` |
| jacoco-maven-plugin | 0.8.16 | Code coverage over both kinds of test |
| maven-dependency-plugin | 3.10.0 | Gives Surefire the path to load Mockito as a Java agent, which current JDKs require |

**Mockito is used only where a database can't produce the situation on demand:**
- a rollback that fails;
- a commit that fails;
- a dropped connection;
- the exact order of `setAutoCommit`, `set_config`, `commit` and `close`.

Everything that depends on PostgreSQL's behaviour is tested against PostgreSQL itself: constraints, triggers, cascades and the SQL.

**Testcontainers was considered and not used.**
- **What it would give:** it starts a throwaway PostgreSQL in Docker for every run, so the tests would need no local database setup and could not reach a real one.
- **Why not here:**
  - It needs a running Docker daemon. That isn't guaranteed in the lab environment, and the suite must not depend on a service that may be missing.
  - The lab is already built around a local PostgreSQL server, which hosts the separate test database described below.

If Docker becomes a standard part of the environment, `DatabaseTestSupport` is the one place to change.

## 2. Unit tests versus integration tests

| | Unit tests | Integration tests |
|---|---|---|
| Naming | `*Test` | `*IT` |
| Run by | Surefire, in `mvn test` | Failsafe, in `mvn verify` |
| Database | None; JDBC objects are mocked | `brightpath_tutoring_test` |
| Classes | `DatabaseConfigTest`, `TestDatabaseTest`, `ModelTest`, `JdbcSupportTest`, `StudentDaoImplTest`, `TutorDaoImplTest`, `MonthlyTutorSummaryDaoImplTest`, `MainTest`, `DemoHistoryTest` | `StudentDaoIT`, `TutorDaoIT`, `MonthlyTutorSummaryDaoIT`, `RealTransactionIT`, `MainIT` |
| Count | 89 | 49 |

Test support classes, in `src/test/java` only:
- **`TestDatabase`:** loads the test database settings, and refuses any database whose name doesn't end in `_test`.
- **`RollbackConnections`:** a connection provider that keeps a whole test inside one transaction that is rolled back.
- **`DatabaseTestSupport`:** the base class for the DAO integration tests. It sets up and rolls back each test's transaction and provides helpers for fixture data.

## 3. Test database

The integration tests use their own database, `brightpath_tutoring_test`. It is built from the same `sql/schema.sql` as production, but holds no seed data.

To create it, or to recreate it, run this from the project folder:

```powershell
psql -h localhost -U postgres -d postgres -f sql/tests/create_test_database.sql
```

The script drops and recreates `brightpath_tutoring_test`, then runs `sql/schema.sql` in it. It touches no other database.

The tests read their connection from `config/database-test.properties`, which is ignored by Git. Create it from the example:

```powershell
Copy-Item config/database-test.properties.example config/database-test.properties
```

| Property | Environment variable | Default in the example |
|---|---|---|
| `db.url` | `BRIGHTPATH_TEST_DB_URL` | `jdbc:postgresql://localhost:5432/brightpath_tutoring_test` |
| `db.user` | `BRIGHTPATH_TEST_DB_USER` | `postgres` |
| `db.password` | `BRIGHTPATH_TEST_DB_PASSWORD` | empty: uses your pgpass file |

**Safeguards:**
- **Separate settings.** The tests read only the `BRIGHTPATH_TEST_DB_*` variables. The application's `BRIGHTPATH_DB_*` variables are ignored, so a terminal set up for production can't redirect the tests.
- **Name check.** Before any test runs, it checks `current_database()` and fails if the name doesn't end in `_test`. This was verified by pointing `BRIGHTPATH_TEST_DB_URL` at `brightpath_tutoring`: every integration test failed with "Refusing to run integration tests against database 'brightpath_tutoring'", and production row counts were unchanged.
- **No configuration means skipped, not failed.** With no config file and no `BRIGHTPATH_TEST_DB_URL`, every integration test is skipped with a message pointing here. The unit tests still run.
  - That is an environment issue, not a code failure, so the build still passes.
  - This was verified when the suite had 40 integration tests (it now has 47): Failsafe's per-class lines showed all 40 skipped and none run. Its overall summary line printed 38 skipped; the per-class lines are the accurate count.

## 4. Isolation strategy

The schema makes ordinary cleanup impossible:
- `audit_log` and `student_rate` reject every `DELETE` and `TRUNCATE`, so history a test creates can never be deleted afterwards;
- the DAOs commit their own transactions.

So the integration tests are isolated by **rolling back** instead:

1. Each test opens one connection to the test database and starts a transaction.
2. The DAOs receive that connection through `RollbackConnections`, which wraps it:
   - when a DAO starts a transaction (`setAutoCommit(false)`), a savepoint is created;
   - `commit()` releases the savepoint;
   - `rollback()` rolls back to the savepoint;
   - `close()` does nothing.

   The DAOs' own commit and rollback code runs unchanged. A failed DAO call undoes only its own work, just as it would against a real connection.
3. Each test creates its own fixtures inside that transaction: a staff user with a unique username, plus any students, tutors, rates, guardians or subjects it needs.
4. After the test, the whole transaction is rolled back. Nothing, not even audit entries, is ever committed.

What this guarantees:
- **No test sees another test's data.**
- **No test depends on what an earlier run left behind.**
- **Run order doesn't matter.** The suite also passed twice with JUnit's random method and class ordering (`MethodOrderer$Random`, `ClassOrderer$Random`).
- **Missing ids are always missing.** Tests that need an id with no record use `-1`. Identity columns start at 1, so that id never exists.
- **The test database keeps no business data.** Row counts were checked before and after the runs: still 0 students and 0 tutors. The only rows that stay are the ones `RealTransactionIT` cannot avoid (below).

**Real commits:** the rollback wrapper means those tests never commit, so `RealTransactionIT` checks real commits separately with ordinary connections:
- a created tutor is visible from another connection;
- a failed write commits nothing.

It uses tutors. Because tutors are audited, it acts as its own SYSTEM staff user, `it.real-transaction`, created on the first run (which records its own creation) and reused after that. The tutor it creates is deleted in a `finally` block. What stays is that staff user, one used identity value and two audit entries per run (the tutor's insert and delete), because the audit log can never be changed.

## 5. What is covered

### Unit tests (89)
- **`DatabaseConfigTest` (10):**
  - reads every setting from the file;
  - environment variables override the file;
  - a blank variable falls back to the file;
  - an empty password means "use pgpass";
  - works with no file when the environment gives every setting;
  - each missing required setting is named in the error;
  - a non-numeric staff user id gets a clear error;
  - `toString` never shows the password.
- **`TestDatabaseTest` (2):** the guard refuses `brightpath_tutoring` and accepts a `_test` database.
- **`ModelTest` (11):** new models have no id and are active; equality covers every field, which the integration tests rely on to compare whole records.
- **`JdbcSupportTest` (24):**
  - a write runs in this order: auto-commit off, `set_config` with the staff user, the work, commit, close;
  - SQL and runtime failures are rolled back and rethrown unchanged;
  - a failed commit is rolled back;
  - a failed rollback doesn't hide the original error;
  - reads use no transaction and wrap errors with a description;
  - SQLSTATE `23001` and `23503` count as "still referenced", while `23505`, `08006` and a missing state don't;
  - a `23503` on `audit_log_changed_by_fkey` (unknown staff user) does not count as "still referenced";
  - SQLSTATE `23505`, `23514`, `23P01` and `23503` count as breaking a data rule, while `P0001` (the audit trigger's missing staff user), `40P01`, `08006` and a missing state don't;
  - a data-rule failure becomes `DataRuleViolationException` with the server's message and the constraint name; an unknown audit actor and other failures stay a plain `DataAccessException`.
- **`StudentDaoImplTest` (11), `TutorDaoImplTest` (10):**
  - a blank, empty or missing name, or an update without an id, is rejected before any connection is opened;
  - an insert that returns no generated key fails with `DataAccessException`, is rolled back, and sets no id;
  - a foreign-key refusal on delete becomes `RecordInUseException`, keeps its cause and is rolled back;
  - other failures stay a plain `DataAccessException`;
  - a connection failure on a read or a write is wrapped as a plain `DataAccessException`, keeping its cause.
- **`MonthlyTutorSummaryDaoImplTest` (3):** a missing month is rejected before any connection is opened; the month is bound as its first day and every column is mapped; a connection failure becomes `DataAccessException`, keeping its cause.
- **`MainTest` (11):** the walkthrough's steps with mocked DAOs:
  - the student and tutor steps create, rename, deactivate and delete only their own demo record, in that order, and the rename keeps the demo record's id;
  - the tutor step shows the refused delete, removes the demo link and subject, then deletes the tutor;
  - when a step fails, the original failure reaches the caller and the demo records it created are still removed; a cleanup that also fails is reported on standard error without hiding the original failure;
  - the monthly report prints one line per tutor, or says the month has no sessions;
  - a refused connection becomes `DataAccessException`, keeping its cause.
- **`DemoHistoryTest` (7):** `Main`'s helper that gives the demo tutor a subject link, with mocked JDBC objects:
  - linking and removing commit, and linking returns the new subject's id;
  - a missing generated subject id, a refused link or a refused removal is rolled back, never committed, and reported as `DataAccessException` keeping its cause;
  - a failed rollback is attached to the original failure as a suppressed exception instead of replacing it;
  - an unchecked failure is rolled back and passed on unwrapped.

### Integration tests (49)

| | `StudentDaoIT` (22) | `TutorDaoIT` (20) |
|---|---|---|
| **Create** | Inserted and read back with the generated id. Stored inactive if created inactive. Audit entry written under the configured staff user. Blank name rejected and nothing inserted. Unknown staff user: the audit foreign key (`23503`) rolls back the insert. | With and without a staff user link. Audit entry written under the configured staff user. Blank name rejected and nothing inserted. Unknown staff user (`23503`) or one already linked to another tutor (`23505`): `DataRuleViolationException` naming the constraint, and nothing inserted. |
| **Retrieve** | By id. Unknown id gives an empty result. `findAll` returns every row, ordered by id. Empty table gives an empty list. | The same four cases. |
| **Update** | Name and active flag saved. Audit entry written. Unknown id returns `false` and creates nothing. Blank name rejected, and the stored row is unchanged. A failed update (audit foreign key) is rolled back, and the stored row is unchanged. | Name, staff user and active flag saved. The staff user link can be cleared to NULL. Unknown id returns `false`. Blank name rejected, and the stored row is unchanged. A unique violation (`23505`) is a `DataRuleViolationException` and leaves the stored row unchanged. |
| **Delete** | A student with no history is removed, with an audit entry. Unknown id returns `false`. A student with a rate, or booked into a session, gets `RecordInUseException`, and the student and the rate or booking are kept. Under an unknown staff user, deleting a student with no history fails as a plain `DataAccessException` (not `RecordInUseException`), and the student is kept. Guardian links are removed by the cascade, and the guardian is kept. | A tutor with no history is removed. Unknown id returns `false`. A tutor with a subject gets `RecordInUseException`, and the tutor and the link are both kept. |
| **Deactivate** | Marked inactive and kept. Unknown id returns `false`. | The same. |

**`MonthlyTutorSummaryDaoIT` (3):** for a tutor with one booked session and one cancelled session in March 2032, the report shows 1 still scheduled, 1 cancelled, nothing delivered and no revenue; a month with sessions lists every tutor exactly once; a month with none returns an empty list.

**`MainIT` (2):** runs the whole walkthrough (`Main.run`) inside one rolled-back transaction. No demo student, tutor, subject or link is left behind, the delete of the tutor with a history is refused, nothing is printed to standard error, and the run writes exactly the twelve audit entries its documentation describes (four each for the student and tutor, two each for the subject and link).

**`RealTransactionIT` (2):** a created tutor is committed and visible from another connection, then deleted. A failed create leaves nothing committed. That test cannot show that `rollback()` is called, because PostgreSQL discards a failed statement anyway; `JdbcSupportTest` checks the rollback call.

## 6. Running the tests

```powershell
./mvnw clean test
```

```powershell
./mvnw clean verify
```

```powershell
./mvnw clean package
```

- **`clean test`** runs the 89 unit tests. No database is needed.
- **`clean verify`** runs the unit tests, builds the jar, runs the 49 integration tests and writes the coverage report to `target/site/jacoco/index.html`.
- **`clean package`** runs the unit tests and builds `target/brightpath-jdbc-1.0.0.jar`.

## 7. Results

Run on Windows 11 with OpenJDK 25.0.5, Maven 3.9.16 (wrapper) and PostgreSQL 18.7.

| Command | Total | Passed | Failed | Skipped |
|---|---|---|---|---|
| `./mvnw clean test` (unit) | 89 | 89 | 0 | 0 |
| `./mvnw clean verify`: unit | 89 | 89 | 0 | 0 |
| `./mvnw clean verify`: integration | 49 | 49 | 0 | 0 |
| `./mvnw clean verify` with random ordering, two runs (before eight tests were added in the independent verification) | 91 each | 91 each | 0 | 0 |

`clean verify` and `clean package` both ended in `BUILD SUCCESS` and produced `target/brightpath-jdbc-1.0.0.jar`.

### Defects the tests found

The first unit test run had 2 failures out of 49 tests. Both were genuine defects in the production code, and both were fixed in it; neither test was weakened.

1. **A failed rollback hid the real error** (`JdbcSupport.write`). If a write failed and the rollback then also failed, for example because the connection dropped, the rollback's exception was thrown instead. The original cause, such as the constraint that was violated, was lost. Now the original exception is thrown, with the rollback failure attached as a suppressed exception.
2. **An unclear error for a bad staff user id** (`DatabaseConfig`). A non-numeric `app.staff-user-id` threw a bare `NumberFormatException` that didn't name the setting, unlike every other configuration error. Now it throws `IllegalStateException` naming `app.staff-user-id` and the bad value.

### Coverage (JaCoCo, unit and integration tests combined)

| Scope | Instructions | Branches | Lines |
|---|---|---|---|
| Everything | 96.0% (1,776 / 1,850) | 93.0% (93 / 100) | 94.4% (356 / 377) |
| Everything except `Main` | 97.0% (1,113 / 1,148) | 94.3% (83 / 88) | 96.1% (224 / 233) |
| `Main` | 94.4% (663 / 702) | 83.3% (10 / 12) | 91.7% (132 / 144) |

- **`Main` is tested by `MainTest`, `DemoHistoryTest` and `MainIT`.** Two parts stay uncovered, by design:
  - `main()` itself, because it loads the production `config/database.properties` (a test would leave permanent audit entries there) and calls `System.exit`, which would stop the test run. `MainIT` runs everything else it does through `Main.run`.
  - The "unexpected: the delete succeeded" message, which a correct schema never reaches because `ON DELETE RESTRICT` always refuses that delete. JaCoCo also reports the `delete` call above it as missed: the call always throws, and a line only counts as covered once execution gets past it.
- **`MonthlyTutorSummaryDaoImpl` is fully covered,** and `JdbcSupport` and the student and tutor DAOs are above 97% of instructions.
- **What's not covered:** the remaining gaps are mainly `catch` blocks for database failures that the tests don't provoke (a failure while deactivating, or while creating a student for reasons other than the audit foreign key).

High coverage shows which code ran, not that it is correct. The assertions are what check the behaviour.

## 8. Known limitations

- **The integration tests need the local test database.** Without it they are skipped, not run. A machine with no PostgreSQL only gets the unit tests.
- **The test database can fall behind the schema.** It is built from `sql/schema.sql` when the script is run. If the schema changes, rerun `create_test_database.sql`.
- **Most integration tests never really commit.** Their commits are savepoints inside a rolled-back transaction. Only `RealTransactionIT` exercises real commits, and only for one tutor per run: every committed change leaves audit entries that can never be deleted.
- **Concurrency isn't tested.** For example, two users updating the same student at once. The DAOs don't lock or check versions, so the later save wins.
- **`main()` and `DatabaseConnection`'s connection settings are only exercised indirectly.** `MainIT` runs everything `main()` does except loading the production configuration and exiting. `DatabaseConnection` is used by `RealTransactionIT`, which connects through it with the password left empty, so through the pgpass file. There is no test for a configured password.
- **Session-level history isn't used as a fixture.** Booking a session needs tutors, subjects, qualifications and the double-booking rules. The delete-protection tests use simpler references instead (a rate for a student, a subject link for a tutor), which are enforced the same way (`ON DELETE RESTRICT`).
