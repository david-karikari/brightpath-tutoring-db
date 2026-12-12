# Bright Path Tutoring Centre — Performance Analysis

A measured review of the PostgreSQL database and the JDBC layer:
1. a baseline on the real data;
2. a test of how the same queries behave at a larger, **synthetic** scale;
3. only the changes the measurements justify.

| Item | Value |
|---|---|
| Server | PostgreSQL 18.7 on Windows 11, localhost. Planner settings at defaults: `shared_buffers` 128 MB, `work_mem` 4 MB, `random_page_cost` 4 |
| Real data | `brightpath_tutoring`: 4 tutors, 7 students, 38 sessions, 38 participations, 152 audit entries |
| Synthetic data | `brightpath_tutoring_perf_test`, a separate database. Not business data (section 3) |
| Plans | [`sql/performance/explain_queries.sql`](../sql/performance/explain_queries.sql): `EXPLAIN (ANALYZE, BUFFERS)` for every query examined |

## Summary

- **There is no genuine bottleneck in the SQL at the centre's real size.** Every business question and DAO query runs in under 1 ms. The only exception is the double-booking lookup, at 2.2–2.5 ms.
- **Two real problems were found and fixed:**
  1. **No planner statistics.** No table had ever been analysed, so the planner was guessing table sizes and was wrong by up to 300 times. The tables are too small for autovacuum to analyse them on its own.
  2. **Name lookups scan the whole student table.** Q4 and Q5 find a student by `full_name`, which had no index. That cost grows with the number of students.
- **The biggest cost in the application is not SQL.** The DAOs open a new connection for every call. That takes about 70 ms per call, against 0.2 ms on a reused connection. The fix is a connection pool, which is outside this task's scope, so it is recommended rather than built (section 8).
- **Correctness is unaffected.** All five business-question results are byte-for-byte unchanged, all constraints and triggers are intact, and all 91 JUnit tests pass.

## 1. What was examined

- **The five business questions:** Q1 to Q5 from `sql/business_questions.sql`.
- **DAO queries:**
  - D1 to D4: `findById` and `findAll` for students and tutors;
  - D5 and D6: the reference lookups behind a refused delete.
- **Lookups the triggers run on every write:**
  - T1: the rate in force, when a student is marked attended;
  - T2: places taken in a session;
  - T3: the double-booking overlap check.
- **Audit history:** A1, the audit history of one student.

For each one, the plans were checked for:
- execution and planning time;
- estimated against actual rows;
- sequential scans against index scans;
- join method;
- sorts;
- shared buffers hit and read.

**Two timing methods were used:**
- **Fresh connection:** median of 7 runs, each on a new psql connection. This was used for the before-and-after comparison on the real data. Planning time on a fresh connection includes loading the system catalogue cache, so it is 2–33 ms while execution is under 1 ms.
- **Warm session:** median of 9–15 runs in one session. This is steadier and was used for the synthetic data and for comparing alternatives.

All buffer reads were cache hits apart from a handful of first reads. Nothing here is limited by disk.

## 2. Baseline on the real data

Fresh-connection timings, median of 7 runs:

| Query | Execution | Buffers hit | Rows est. / actual (top) | Worst misestimate | Sequential scans |
|---|---|---|---|---|---|
| Q1 sessions per tutor | 0.466 ms | 44 | 1,060 / 4 | ×265 (tutor) | session_participant, tutor, tutoring_session |
| Q2 revenue by subject | 0.494 ms | 80 | 1,200 / 4 | ×300 (subject) | subject, tutoring_session |
| Q3 attendance | 0.975 ms | 128 | 1,180 / 7 | ×200 | student, tutoring_session |
| Q4 session history | 0.978 ms | 26 | 5 / 4 | ×16 | tutoring_session |
| Q5 rate on a date | 0.198 ms | 8 | 1 / 1 | ×82 (student_rate) | student, student_rate |
| D1 student by id | 0.134 ms | 5 | 1 / 1 | ×1 | — (primary key) |
| D2 all students | 0.114 ms | 2 | 1,180 / 7 | ×169 | — |
| D3 tutor by id | 0.130 ms | 5 | 1 / 1 | ×1 | — (primary key) |
| D4 all tutors | 0.098 ms | 2 | 1,060 / 4 | ×265 | — |
| D5 a student's sessions | 0.128 ms | 5 | 1 / 1 | ×3 | — |
| D6 a tutor's sessions | 0.046 ms | 1 | 1 / 1 | ×1 | tutoring_session |
| T1 rate in force | 0.068 ms | 5 | 1 / 1 | ×1 | — (`student_rate_one_per_day`) |
| T2 places taken | 0.165 ms | 5 | 1 / 1 | ×3 | — (primary key) |
| T3 overlap check | 2.150 ms | 47 | 1 / 0 | ×1 | — (GiST exclusion index) |
| A1 audit history | 0.063 ms | 3 | 1 / 1 | ×1 | — (`audit_log_entity_idx`) |

**What the baseline shows:**
- **No statistics.** `pg_class.reltuples` was `-1` for 11 of the 13 tables, meaning they had never been analysed. Autovacuum only analyses a table after 50 rows plus 10% of the table have changed. The seed inserts 38 sessions, so these tables never reached that point. The planner fell back to default size guesses, such as 1,060 tutors where there are 4, and chose plans for tables 100–300 times larger than they are.
- **Every query is fast anyway.** With tables this small, any plan finishes in well under a millisecond. The baseline can't reveal bottlenecks that only appear at scale, so section 3 tests that separately.

## 3. Synthetic scale experiment

**This is generated data.** Nothing in it is a real student, tutor or session.

It lives in a separate database, `brightpath_tutoring_perf_test`, built by [`sql/performance/synthetic_scale_data.sql`](../sql/performance/synthetic_scale_data.sql) from the same `schema.sql`. Every row went through the real constraints and triggers: double-booking prevention, rate-in-force billing, capacity checks and auditing.

The generated data:
- **People:** 40 tutors, 12 subjects and 4,000 students, with 6,001 rates.
- **Sessions:** two years, from 2024-01-01 to 2025-12-31. That gives 83,540 sessions, 96,138 participations and 1,394 reschedules.
- **Audit:** 265,615 audit entries, written by the triggers.

The names "Abena Osei" and "Kojo Mensah" are reused so that Q4 and Q5 have something to find.

This is about 2,200 times the real session count. **It shows how plans change as tables grow. It does not predict production performance**: the data's distribution is artificial, everything fits in memory, and nothing else was running.

### Synthetic baseline (warm session, after VACUUM ANALYZE)

| Query | Execution | Buffers hit | How `session_participant` is read |
|---|---|---|---|
| Q1 | 18.27 ms | 889 | Sequential scan (all 96,138 rows), hash semi-join |
| Q2 | 17.34 ms | 889 | Sequential scan, hash join |
| Q3 | 32.61 ms | 1,163 | Sequential scan, hash join |
| Q4 | 0.54 ms | 185 | Bitmap scan by student; **student found by sequential scan** |
| Q5 | 0.27 ms | 38 | —; **student found by sequential scan** |
| D1–D6, T1–T3, A1 | 0.06–4 ms | 1–71 | All use their indexes |

Every DAO, trigger and audit lookup stays fast at this size. The existing indexes do their job: primary keys, `student_rate_one_per_day`, the GiST exclusion index and `audit_log_entity_idx`.

## 4. Bottlenecks investigated

### 4.1 Q1–Q3 read the whole participant table

The plans are sound up to the join. The February filter on `tutoring_session` uses `tutoring_session_start_idx`, which finds 6,455 index entries and 3,104 held sessions. The join to `session_participant` then hashes all 96,138 participations to find the 3,300 that belong to February. That cost grows with the whole history, not with one month.

Alternatives measured, warm session, before VACUUM:

| Variant | Q1 | Q2 | Q3 | Verdict |
|---|---|---|---|---|
| Default plan (hash join, sequential scan) | 16.90 ms | 18.62 ms | 42.77 ms | — |
| `random_page_cost = 1.1` (the usual SSD setting) | 8.80 ms | 22.12 ms | 54.50 ms | Mixed: Q1 faster, Q2 and Q3 slower |
| Hash joins disabled: index lookup per session | 70.76 ms | 74.34 ms | 109.82 ms | 3–4 times slower: the planner's choice is right |
| Covering index `(tutoring_session_id) INCLUDE (student_id, attendance_status, applied_hourly_rate_ghs)`, default settings | 14.47 ms | 14.91 ms | 38.40 ms | Index **not used**; differences are noise |
| The same covering index plus `random_page_cost = 1.1` | 5.76 ms | 7.76 ms | 29.87 ms | Faster, but only with both changes |

**Decision: no change.**
- The only real gain, about 10 ms on Q1 and Q2, needs two changes together:
  - a 4.7 MB index that mostly duplicates the 4.7 MB primary key, on the table written most often (every booking, every attendance record);
  - a planner setting that depends on the server's storage.
- Q1–Q3 are monthly reports. Under 50 ms at two years of history isn't a bottleneck.

**When to revisit:** if many years of history make these reports slow, the better options are:
- a partial covering index for attended participations only;
- summary tables for closed months, refreshed from the history. The history itself must stay: the design never deletes sessions, rates or audit entries (MODEL.md AMB-16, DR-13), and partitioning `tutoring_session` by date would weaken the double-booking exclusion constraint: on a partitioned table it must compare the partition key with equality, so it would miss overlaps between partitions;
- the covering index plus an SSD-tuned `random_page_cost`, set at database level once the storage is known.

### 4.2 Students are looked up by name with a full scan

Q4 and Q5 begin with `student.full_name = '...'`. `student` had no index on `full_name`, so every name lookup read the whole table. That is 4,000 rows at synthetic scale, and it grows with every student ever enrolled. Inactive students are kept, never deleted.

**Decision: add `student_full_name_idx` on `student (full_name)`.**
- **Query pattern:** finding a student by name. Q4 and Q5 do it, and it is the usual front-desk lookup.
- **Cost:** 176 kB at 4,000 students.
- **Write overhead:** one extra index entry when a student is created or renamed. Both are rare, compared with sessions and participations.

### 4.3 Missing planner statistics

**Decision:**
- `ANALYZE` the `brightpath` tables in the migration;
- add the same `ANALYZE` at the end of `sql/seed.sql`, so every fresh build starts with correct statistics.

`ANALYZE` changes no rows. It only records sizes and value distributions.

### 4.4 The JDBC layer: connection per call

`JdbcSupport` opens a new connection for every DAO call and closes it afterwards. Measured on `StudentDao.findById`, 200 calls after a warm-up, two runs:

| Connection handling | Median | 95th percentile |
|---|---|---|
| New connection per call (as built) | 72.6 ms / 67.3 ms | 201 ms / 205 ms |
| One reused connection | 0.21 ms / 0.23 ms | 0.29 ms / 0.32 ms |

The query takes about 0.2 ms; the rest is connecting. That includes:
- SCRAM-SHA-256 authentication, which is deliberately expensive;
- the pgpass lookup;
- the driver's start-up queries;
- PostgreSQL on Windows starting a new server process for each connection.

**Decision: recommend, don't change.** A connection pool such as HikariCP is the standard fix. It is an architectural change, which this task excludes. Because the DAOs depend only on `ConnectionProvider`, a pool can be added later by replacing `DatabaseConnection` and nothing else.

### 4.5 Indexes reviewed and kept

- **Foreign keys without an index:** six foreign keys to `staff_user` have no index of their own: `audit_log.changed_by`, `student_rate.authorized_by`, `tutoring_session.cancelled_by`, `tutor_subject.confirmed_by`, `session_reschedule.rescheduled_by` and `progress_note.recorded_by`.
  - PostgreSQL only checks them when a staff user is deleted or renumbered, and staff are deactivated, not deleted.
  - Indexing them would add write cost to every audit, rate and session insert. `audit_log` is the most-written table: 265,615 rows at synthetic scale.
  - So they are deliberately left unindexed.
- **Existing indexes:** every one has a documented query pattern (DDL_DESIGN §4.2). `pg_stat_user_indexes` on the real database shows almost no use, but only because tables this small are cheaper to scan directly. That isn't evidence that any index is redundant, so none was removed.
- **Subject lookup in Q4:** `subject.subject_name = 'Science'` cannot use `subject_name_unique`, which indexes `lower(subject_name)`. The table has 12 rows, so no change.
- **Q3 output size:** when this was measured, Q3 returned every student with a `slipping` flag, so 4,000 students meant sorting and returning 4,000 rows. It was not changed then. Q3 has since been changed (revision 4) to return only the students with two or more misses, so this no longer applies.

## 5. Changes made

| File | Change |
|---|---|
| [`sql/performance_indexes.sql`](../sql/performance_indexes.sql) (new) | Migration for an existing database: `CREATE INDEX CONCURRENTLY IF NOT EXISTS student_full_name_idx`, then `ANALYZE` of the 13 tables. No constraints, no row changes. Safe to run more than once. |
| `sql/schema.sql` | The same `student_full_name_idx`, for new builds |
| `sql/seed.sql` | `ANALYZE` of the 13 tables after the seed commits |
| [`sql/performance/explain_queries.sql`](../sql/performance/explain_queries.sql) (new) | `EXPLAIN (ANALYZE, BUFFERS)` for every query examined |
| [`sql/performance/synthetic_scale_data.sql`](../sql/performance/synthetic_scale_data.sql) (new) | Builds the separate synthetic database |
| `docs/DDL_DESIGN.md` | The new index added to the index table (§4.2) |

The migration was run on `brightpath_tutoring`, on the test database and on the synthetic database. A second run on `brightpath_tutoring` skipped the existing index and exited cleanly.

## 6. Before and after

### Real data: fresh connection, median of 7, same method before and after

| Query | Before | After | Change | Explanation |
|---|---|---|---|---|
| Q1 | 0.466 ms, 44 buffers, est. 1,060 / actual 4 | 0.226 ms, 9 buffers, est. 4 / 4 | −52%, −80% buffers | Correct estimates; the planner now scans the tiny tables directly |
| Q2 | 0.494 ms, 80 buffers, est. 1,200 / 4 | 0.261 ms, 9 buffers, est. 4 / 4 | −47%, −89% buffers | The same |
| Q3 | 0.975 ms, 128 buffers, est. 1,180 / 7 | 0.470 ms, 15 buffers, est. 7 / 7 | −52%, −88% buffers | The same |
| Q4 | 0.978 ms, 26 buffers | 1.374 ms, 13 buffers | +0.4 ms, −50% buffers | Fewer buffers. The time difference is within run-to-run noise (single runs ranged widely) |
| Q5 | 0.198 ms, 8 buffers | 0.193 ms, 8 buffers | none | With 7 students, a scan is as cheap as the index |
| D1–D6, T1–T3, A1 | 0.05–2.2 ms | 0.07–2.5 ms | within noise | Already index lookups, or tables too small to matter |

**What this shows:**
- **The reliable gains are structural:** estimates went from up to 300 times wrong to exact, and buffers per query fell by up to 89%.
- **The timings are fractions of a millisecond,** close to measurement noise on a 38-session database. They don't show a meaningful speed difference for users.

### Synthetic data: warm session, after VACUUM ANALYZE

| Query | Before | After | Change | Explanation |
|---|---|---|---|---|
| Q4 | 0.54 ms, 185 buffers; student by sequential scan | 0.34 ms, 154 buffers; student by `student_full_name_idx` | −37% | The name lookup no longer reads the student table |
| Q5 | 0.27 ms, 38 buffers; student by sequential scan | 0.05 ms, 7 buffers; index scan | −81%, −82% buffers | The same |
| Q1 | 18.27 ms | 13.54 ms | not attributable | Identical plan. The difference is run-to-run variation (8–15 runs ranged 13–22 ms) |
| Q2 | 17.34 ms | 15.57 ms | not attributable | Identical plan |
| Q3 | 32.61 ms | 31.26 ms | not attributable | Identical plan |

**Expected benefit at larger scale (not measured):**
- **Name lookups:** without the index they read the whole student table, so their cost grows in line with the number of students. With it, a lookup reads a few index pages however large the table gets.
- **Q1–Q3:** their cost will keep growing with total participation history (section 4.1).

## 7. Correctness validation

| Check | Result |
|---|---|
| Business questions Q1–Q5 and checks V1–V5 on `brightpath_tutoring` | Output **byte-for-byte identical** before and after the migration (compared with `diff`) |
| Data and rules on `brightpath_tutoring` | The same 118 constraints and 23 triggers; `tutoring_session` and `session_participant` contents identical (MD5 of all rows); audit log still 152 entries |
| `sql/tests/validate_schema_rejections.sql` | 55 of 55 invalid changes still rejected |
| `sql/tests/validate_seed.sql` on `brightpath_tutoring` | 37 PASS, 1 FAIL. Check 36 expects no audit entries from anyone but the import, and finds 28: the JDBC demonstration runs from Task 7, recorded under `centre.manager`. The audit log is append-only, so these are permanent. The count was 152 before and after this task. It reflects the database's history, not the migration. (Check 36 has since been narrowed to the seed's own transaction, so it now passes after demo runs.) |
| Fresh build in a throwaway database: `schema.sql`, `load_raw_csv.sql`, `seed.sql` | All ran cleanly once `raw_brightpath` existed. On an empty database `load_raw_csv.sql` stopped at its first line, `DROP SCHEMA` without `IF EXISTS`; this was later fixed by adding `IF EXISTS`. `validate_seed.sql` gave 38 of 38 PASS. All 15 `validate_schema.sql` values matched. 55 of 55 rejections. Statistics present straight after seeding. Business-question output identical to production. The database was then dropped. |
| JUnit: `./mvnw clean verify` | 51 of 51 unit tests and 40 of 40 integration tests passed; `BUILD SUCCESS`; jar built |
| JDBC application | `Main` ran to "Finished." against the synthetic database, so the real audit log got no new demonstration entries |

**Note on the test database:** `create_test_database.sql` could not drop and recreate it during this check, because pgAdmin had two open connections to it. The migration had already been applied to it, and the new index was confirmed present before the tests ran.

## 8. Limitations and recommendations

**Limitations of this analysis:**
- **Small real dataset.** The real database is tiny. Its timings are sub-millisecond and close to noise, so they show plan quality (estimates, buffers), not user-visible speed.
- **Synthetic data has limits.** It is uniform and generated, fits entirely in memory, and was measured on one laptop with nothing else running. It shows how plans change with size, not production latency or concurrency.
- **No concurrency testing.** Locking and contention were not tested: triggers take `FOR NO KEY UPDATE` locks on sessions, and the exclusion constraint checks for overlaps.

**Recommendations for production-scale monitoring:**
1. **Add a connection pool.** For example, HikariCP behind `ConnectionProvider`. This is the largest measured cost (section 4.4).
2. **Enable `pg_stat_statements`.** Review the most frequent and slowest statements monthly, rather than guessing.
3. **Watch statistics and vacuuming.** Check `pg_stat_user_tables` for last analyse and vacuum times, and dead rows. Run `ANALYZE` after any bulk load, as the seed now does.
4. **Review index usage after a few months of real use.** Use `pg_stat_user_indexes` to see which indexes are scanned and how large they are. An index with no scans is a candidate for review, not for automatic removal. Indexes that back a foreign key, such as `tutoring_session_tutor_subject_idx` and `tutoring_session_subject_idx`, also serve the checks the database makes when a referenced row is deleted or changed (DDL_DESIGN §4.2), so keep them.
5. **Set `random_page_cost` for the actual storage.** About 1.1 on SSD, set per database. Re-test Q1–Q3 with the covering index from section 4.1 at the same time.
6. **Plan for history growth.** Once the reports slow down, consider monthly summary tables or a separate reporting copy. Sessions, participations, rates and audit entries are kept permanently by design, so they are not archived away or deleted. `audit_log` grows about three times faster than sessions: 265,615 entries for 83,540 sessions here.
7. **Log slow queries.** Set `log_min_duration_statement` to around 200 ms to catch regressions.

## 9. Reproducing the measurements

```powershell
psql -h localhost -U postgres -d brightpath_tutoring -f sql/performance/explain_queries.sql
```

```powershell
psql -h localhost -U postgres -d postgres -f sql/performance/synthetic_scale_data.sql
```

```powershell
psql -h localhost -U postgres -d brightpath_tutoring_perf_test -f sql/performance/explain_queries.sql
```

```powershell
psql -h localhost -U postgres -d brightpath_tutoring -f sql/performance_indexes.sql
```

`explain_queries.sql` uses ids from the real data (student 4, tutor 1, session 36). On the synthetic database the same ids exist but refer to synthetic rows.

**Later change (revision 3):** Q4 in `sql/business_questions.sql` and `sql/performance/explain_queries.sql` now also looks up the rate in force on each date of the history: one small lookup on `student_rate` per history row (a sequential scan of 9 rows on the real data, 0.9 ms in total for Q4). The Q4 timings above were measured on the earlier version.
