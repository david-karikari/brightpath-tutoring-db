# Bright Path Tutoring Centre — JDBC Data Access Layer

A small Java application that reads and changes the existing `brightpath` PostgreSQL schema through plain JDBC. It provides create, read, update and delete for **students** and **tutors**, using the DAO pattern, and includes a runnable `Main` class that walks through each operation.

| Item | Value |
|---|---|
| Java | Compiled for Java 21 (`maven.compiler.release` 21). Built and run on OpenJDK 25.0.5. |
| Build | Maven 3.9.16 through the committed Maven wrapper (`mvnw`, `mvnw.cmd`); no separate Maven install is needed |
| Driver | `org.postgresql:postgresql` 42.7.15, the official PostgreSQL JDBC driver |
| Database | The existing `brightpath_tutoring` database and `brightpath` schema ([DDL_DESIGN.md](DDL_DESIGN.md)); the schema was not changed for Java |

## 1. Why students and tutors

- **Both are central to the business.** Every session has one tutor, and every booking, rate and attendance record belongs to a student. All five business questions start from one of them.
- **Their relationships decide what CRUD may do.** Both have long histories in other tables, protected by `ON DELETE RESTRICT`:
  - a student is referenced by `student_rate` and `session_participant`;
  - a tutor is referenced by `tutor_subject`, and through it by `tutoring_session`, whose (`tutor_id`, `subject_id`) refers to `tutor_subject`.

  Deleting either would destroy the records that bills, attendance and audits rely on. The DAOs therefore have to handle a delete the database refuses, and offer deactivation (`is_active`) as the supported alternative.
- **Each shows a different kind of relationship:**
  - **`tutor.staff_user_id`:** an optional, unique foreign key to `staff_user`, mapped to a nullable `Long`.
  - **`student`:** audited. Its trigger refuses any change that does not say which staff user made it. The DAO has to supply that inside each transaction.
- **Not chosen:** `tutoring_session` and `student_rate` carry the business rules (no double booking, effective dating, rate-at-the-time billing). Full update and delete on them would mean rewriting history, which the model forbids. They are better served by dedicated operations than by generic CRUD.

## 2. Structure

```
pom.xml, mvnw, mvnw.cmd, .mvn/wrapper/       Maven build and wrapper
config/database.properties.example           Configuration template (committed)
config/database.properties                   Local configuration (ignored by Git)
src/main/java/com/brightpath/
  config/
    DatabaseConfig.java        Reads the URL, user, password and staff user id from the file and environment
    ConnectionProvider.java    Interface: "give me a connection"
    DatabaseConnection.java    Opens connections through the PostgreSQL driver
  model/
    Student.java               brightpath.student: id, full name, active flag
    Tutor.java                 brightpath.tutor: id, full name, optional staff user id, active flag
  dao/
    CrudDao.java               Generic CRUD interface: create, findById, findAll, update, delete, deactivate
    StudentDao.java            Student DAO interface
    TutorDao.java              Tutor DAO interface
    DataAccessException.java   Unchecked wrapper for a failed database operation
    RecordInUseException.java  A delete refused because other records refer to the row
  dao/impl/
    JdbcSupport.java           Shared plumbing: connections, transactions, staff user, error classification
    StudentDaoImpl.java        SQL and JDBC for students
    TutorDaoImpl.java          SQL and JDBC for tutors
  app/
    Main.java                  Runs each CRUD operation against the database
src/test/java/com/brightpath/  JUnit 5 unit and integration tests (see TESTING.md)
```

### Why the DAO pattern

- **SQL stays in one place.** All SQL and JDBC live in the `dao.impl` classes. The models are plain Java objects that know nothing about the database. `Main` works only through the `StudentDao` and `TutorDao` interfaces.
- **Easy to change and to test.** Each DAO is written against an interface. A caller can be given a different implementation, such as a test double, without changing. The connection source is also an interface (`ConnectionProvider`), so the tests point the DAOs at a test database ([TESTING.md](TESTING.md)).
- **Only as much abstraction as it pays for:**
  - **One generic interface.** `CrudDao<T>` holds the six operations both entities share. The entity interfaces extend it, so each has a name to add entity-specific queries to later.
  - **No base class.** Repeated plumbing went into one small helper, `JdbcSupport`. There is no ORM, connection pool, framework or abstract DAO hierarchy.

## 3. How it works

### Connecting

1. `DatabaseConfig` loads the settings (section 4).
2. `DatabaseConnection` passes the URL, user and password to `DriverManager.getConnection`. The driver is found automatically from the classpath.
3. Each DAO operation opens its own connection and closes it when the operation ends.

An application making a handful of calls doesn't need a connection pool. Because the DAOs only depend on `ConnectionProvider`, a pool could be added later without changing them.

### Using PreparedStatement

- **Every statement is a `PreparedStatement`.** Values are always bound with `setString`, `setLong`, `setBoolean` or `setNull`. No SQL is built by joining strings with values.
- **The SQL is fixed.** Each statement is a `static final` text block that names its schema, table and columns. There is no `SELECT *`.
- **New ids come back from the insert.** `INSERT ... RETURNING student_id` (or `tutor_id`) returns the id the identity column generated, which is set on the object.
- **Missing values are bound as SQL NULL.** A missing staff user is bound with `setNull(..., Types.BIGINT)`. When reading, `wasNull()` maps NULL back to `null` instead of 0.
- **Results are read with a `ResultSet`, by column name.** A `map` method in each DAO turns a row into a model object.

### Transactions and the audit trigger

The schema audits student changes with a trigger, and the trigger refuses a change unless the session setting `brightpath.staff_user_id` says who made it. So every write goes through `JdbcSupport.write`, which:

1. opens a connection and turns auto-commit off;
2. runs `SELECT set_config('brightpath.staff_user_id', ?, true)` with the configured staff user. The `true` makes the setting last only for this transaction, so it cannot leak into another;
3. runs the statement, then commits;
4. rolls back and rethrows if anything fails. If the rollback itself fails, that error is attached to the original one as a suppressed exception, so the real cause is never lost.

The audit log therefore records every create, update, deactivation and delete under a real staff user (`centre.manager`, id 2, by default). The trigger is never bypassed.

### Resources and exceptions

- **Resources:** every `Connection`, `PreparedStatement` and `ResultSet` is opened in try-with-resources and is closed even when an error occurs.
- **Two unchecked exceptions:**
  - **`DataAccessException`:** wraps a `SQLException` with a message that says what failed. The original exception is kept as the cause, so the SQLSTATE and server detail are not lost.
  - **`RecordInUseException`:** a subclass, thrown when a delete is refused because other rows refer to the record. `ON DELETE RESTRICT` raises SQLSTATE `23001` and `NO ACTION` raises `23503`; both are recognised. One `23503` is excluded: a violation of `audit_log_changed_by_fkey` means the configured staff user does not exist, not that the record has history, so it stays a plain `DataAccessException`.
- **Nothing is swallowed.** The return values never hide a failure:
  - `update`, `delete` and `deactivate` return `true` only if exactly one row changed, and `false` only when no record has that id;
  - every other failure throws;
  - `findById` returns `Optional.empty()` when there is no record, not `null`.
- **Bad input fails before SQL runs.** A blank name or an update without an id throws `IllegalArgumentException`.

## 4. Configuration

Settings come from `config/database.properties`. An environment variable, if set, overrides the matching property.

| Property | Environment variable | Example |
|---|---|---|
| `db.url` | `BRIGHTPATH_DB_URL` | `jdbc:postgresql://localhost:5432/brightpath_tutoring` |
| `db.user` | `BRIGHTPATH_DB_USER` | `postgres` |
| `db.password` | `BRIGHTPATH_DB_PASSWORD` | leave empty to use the pgpass file |
| `app.staff-user-id` | `BRIGHTPATH_STAFF_USER_ID` | `2` (`centre.manager`) |

**Keeping secrets out of Git:**
- `config/database.properties` is listed in `.gitignore`. Only `config/database.properties.example`, which has no password, is committed.
- If `db.password` is empty, the application sends no password. The PostgreSQL driver then reads the same pgpass file that psql uses (`%APPDATA%\postgresql\pgpass.conf` on Windows, `~/.pgpass` elsewhere), so no password has to be written anywhere new.
- `DatabaseConfig.toString()` leaves the password out.
- If a required setting is missing, the application stops with a message naming the setting and the example file.

## 5. Build and run

From the project folder, in PowerShell:

```powershell
Copy-Item config/database.properties.example config/database.properties
```

```powershell
./mvnw compile exec:java
```

Edit `config/database.properties` between the two commands if your database differs from the example. The first run downloads Maven and the driver into `~/.m2`.

### What `Main` does

It changes only the records it creates itself (student Ama Boateng, tutor Kwesi Asante) and deletes them at the end. For students and then tutors it:

1. creates a new record and prints the id the database assigned;
2. reads it back by id;
3. updates its name and reads it again;
4. lists all records;
5. deactivates the new record and shows `active=false`;
6. deletes it, which is permitted because it has no history, and shows that it is gone;
7. tries to delete a seeded record with history (Selorm Agbeko, Mr Adjei). The database refuses, the DAO reports `RecordInUseException`, and the record is shown unchanged.

If a step fails part-way, a `finally` block removes the new record so it is not left behind.

### Result of the run

All steps succeeded and the program exited with code 0. The output began:

```
== Connection ==
Connected to jdbc:postgresql://localhost:5432/brightpath_tutoring as postgres
PostgreSQL 18.7, driver PostgreSQL JDBC Driver 42.7.15
```

The two refused deletes printed:

```
Trying to delete Selorm Agbeko, who has sessions and rates:
  Refused: Student 1 has rates, sessions or other history and cannot be deleted; deactivate the student instead
Trying to delete Mr Adjei, who has sessions and subjects:
  Refused: Tutor 1 has sessions or subjects on record and cannot be deleted; deactivate the tutor instead
```

**Checked after the run:**
- The `student` and `tutor` tables hash the same as before: 7 students and 4 tutors, unchanged.
- `student_rate` and `session_participant` still hold 9 and 38 rows.

## 6. Limitations imposed by the business rules

- **Delete works only for records with no history.** In practice that means a record created by mistake. Students and tutors with rates, sessions or subjects cannot be deleted. The database refuses, and the DAO reports it as `RecordInUseException`. The supported alternative is `deactivate`, which keeps every historical record.
- **Deleting a student also deletes their guardian links.** `student_guardian` is `ON DELETE CASCADE`, so the student's links to guardians go with them; the guardians themselves are kept. A student with rates or sessions cannot be deleted at all.
- **Each run leaves traces in the database:**
  - **Audit entries:** each student change writes an audit entry, as the model requires. Each run adds four `audit_log` rows for the new student: insert, update, deactivate and delete. Tutors have no audit trigger in the schema.
  - **Used ids:** identity values are not reused, so each run uses up one student id and one tutor id.
- **Linking a tutor to a staff user:**
  - `staff_user_id` must name an existing staff user and cannot be shared by two tutors.
  - The database enforces both. A violation surfaces as `DataAccessException` with the server's message.
  - No staff user is free in the seed data, so `Main` leaves the link empty.
- **Deactivation is recorded but not yet enforced elsewhere.** The schema doesn't stop an inactive student or tutor from being booked. That rule would belong in the session-booking logic, not in these DAOs.
