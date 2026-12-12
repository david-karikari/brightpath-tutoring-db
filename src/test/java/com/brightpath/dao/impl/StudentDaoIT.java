package com.brightpath.dao.impl;

import com.brightpath.dao.DataAccessException;
import com.brightpath.dao.RecordInUseException;
import com.brightpath.model.Student;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Nested;
import org.junit.jupiter.api.Test;

import java.math.BigDecimal;
import java.sql.SQLException;
import java.time.LocalDate;
import java.util.List;
import java.util.UUID;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertInstanceOf;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** StudentDaoImpl against the PostgreSQL test database; each test is rolled back. */
class StudentDaoIT extends DatabaseTestSupport {

    StudentDaoImpl students;

    @BeforeEach
    void createDao() {
        students = new StudentDaoImpl(database, staffUserId);
    }

    long insertStudent(String name) throws SQLException {
        return insertReturningId("""
                INSERT INTO brightpath.student (full_name)
                VALUES (?)
                RETURNING student_id""", name);
    }

    long auditEntries(long studentId, String action, long changedBy) throws SQLException {
        return queryLong("""
                SELECT count(*)
                FROM brightpath.audit_log
                WHERE entity_name = 'student'
                  AND entity_key::jsonb = jsonb_build_object('student_id', ?::bigint)
                  AND action = ?
                  AND changed_by = ?""", studentId, action, changedBy);
    }

    @Nested
    class Create {

        @Test
        void insertsTheStudentAndAssignsAnId() {
            Student created = students.create(new Student("Akosua Ampofo"));

            assertNotNull(created.getId(), "the database should assign an id");
            assertEquals(new Student(created.getId(), "Akosua Ampofo", true),
                    students.findById(created.getId()).orElseThrow());
        }

        @Test
        void storesAStudentCreatedAsInactive() {
            Student created = students.create(new Student(null, "Yaw Darko", false));

            assertFalse(students.findById(created.getId()).orElseThrow().isActive());
        }

        @Test
        void recordsTheInsertInTheAuditLogUnderTheConfiguredStaffUser() throws SQLException {
            Student created = students.create(new Student("Akosua Ampofo"));

            assertEquals(1, auditEntries(created.getId(), "INSERT", staffUserId));
        }

        @Test
        void rejectsABlankNameAndInsertsNothing() throws SQLException {
            long before = countStudents();

            assertThrows(IllegalArgumentException.class, () -> students.create(new Student("  ")));

            assertEquals(before, countStudents());
        }

        @Test
        void failsAndInsertsNothingWhenTheStaffUserDoesNotExist() throws SQLException {
            long before = countStudents();
            StudentDaoImpl unknownStaff = new StudentDaoImpl(database, UNKNOWN_ID);

            DataAccessException thrown = assertThrows(DataAccessException.class,
                    () -> unknownStaff.create(new Student("Akosua Ampofo")));

            SQLException cause = assertInstanceOf(SQLException.class, thrown.getCause());
            assertEquals("23503", cause.getSQLState(), "audit_log.changed_by must reference a staff user");
            assertEquals(DataAccessException.class, thrown.getClass(), "a configuration problem, not a data rule");
            assertEquals(before, countStudents(), "the student insert must be rolled back with the audit entry");
        }
    }

    @Nested
    class Retrieve {

        @Test
        void findsAnExistingStudentById() throws SQLException {
            long id = insertStudent("Kofi Boateng");

            assertEquals(new Student(id, "Kofi Boateng", true), students.findById(id).orElseThrow());
        }

        @Test
        void returnsEmptyForAnIdThatDoesNotExist() {
            assertTrue(students.findById(UNKNOWN_ID).isEmpty());
        }

        @Test
        void findAllReturnsEveryStudentOrderedById() throws SQLException {
            long first = insertStudent("Kofi Boateng");
            long second = insertStudent("Akua Sarpong");
            long third = insertStudent("Nana Owusu");

            List<Student> all = students.findAll();

            assertEquals(countStudents(), all.size(), "every row should be returned");
            assertEquals(List.of(first, second, third),
                    all.stream().map(Student::getId).filter(id -> id >= first).toList());
            assertTrue(isSortedById(all), "students should be ordered by id: " + all);
        }

        @Test
        void findAllReturnsAnEmptyListWhenThereAreNoStudents() throws SQLException {
            execute("DELETE FROM brightpath.student");

            assertEquals(List.of(), students.findAll());
        }

        private boolean isSortedById(List<Student> list) {
            for (int i = 1; i < list.size(); i++) {
                if (list.get(i - 1).getId() >= list.get(i).getId()) {
                    return false;
                }
            }
            return true;
        }
    }

    @Nested
    class Update {

        @Test
        void savesTheNewNameAndActiveFlag() throws SQLException {
            long id = insertStudent("Kofi Boateng");
            Student changed = new Student(id, "Kofi Boateng-Mensah", false);

            assertTrue(students.update(changed));

            assertEquals(changed, students.findById(id).orElseThrow());
        }

        @Test
        void recordsTheChangeInTheAuditLog() throws SQLException {
            long id = insertStudent("Kofi Boateng");

            students.update(new Student(id, "Kofi Boateng-Mensah", true));

            assertEquals(1, auditEntries(id, "UPDATE", staffUserId));
        }

        @Test
        void returnsFalseForAnIdThatDoesNotExistAndCreatesNothing() throws SQLException {
            long before = countStudents();

            assertFalse(students.update(new Student(UNKNOWN_ID, "Nobody", true)));

            assertEquals(before, countStudents());
        }

        @Test
        void aBlankNameIsRejectedAndTheStoredStudentIsUnchanged() throws SQLException {
            long id = insertStudent("Kofi Boateng");

            assertThrows(IllegalArgumentException.class, () -> students.update(new Student(id, "", false)));

            assertEquals(new Student(id, "Kofi Boateng", true), students.findById(id).orElseThrow());
        }

        @Test
        void aFailedUpdateIsRolledBackAndTheStoredStudentIsUnchanged() throws SQLException {
            long id = insertStudent("Kofi Boateng");
            StudentDaoImpl unknownStaff = new StudentDaoImpl(database, UNKNOWN_ID);

            assertThrows(DataAccessException.class,
                    () -> unknownStaff.update(new Student(id, "Kofi Boateng-Mensah", false)));

            assertEquals(new Student(id, "Kofi Boateng", true), students.findById(id).orElseThrow());
        }
    }

    @Nested
    class Delete {

        @Test
        void removesAStudentWithNoHistory() throws SQLException {
            long id = insertStudent("Kofi Boateng");

            assertTrue(students.delete(id));

            assertTrue(students.findById(id).isEmpty());
            assertEquals(1, auditEntries(id, "DELETE", staffUserId));
        }

        @Test
        void returnsFalseForAnIdThatDoesNotExist() {
            assertFalse(students.delete(UNKNOWN_ID));
        }

        @Test
        void refusesAStudentWithARateAndKeepsTheStudentAndTheRate() throws SQLException {
            long id = insertStudent("Kofi Boateng");
            insertReturningId("""
                    INSERT INTO brightpath.student_rate (student_id, effective_from, hourly_rate_ghs, authorized_by)
                    VALUES (?, ?, ?, ?)
                    RETURNING student_rate_id""", id, LocalDate.of(2025, 2, 1), new BigDecimal("60.00"), staffUserId);

            RecordInUseException thrown = assertThrows(RecordInUseException.class, () -> students.delete(id));

            assertTrue(thrown.getMessage().contains("deactivate"), thrown.getMessage());
            assertTrue(students.findById(id).isPresent(), "the student must still exist");
            assertEquals(1, queryLong("SELECT count(*) FROM brightpath.student_rate WHERE student_id = ?", id));
        }

        @Test
        void anUnknownStaffUserIsAGeneralFailureNotAClaimOfHistory() throws SQLException {
            long id = insertStudent("Kofi Boateng");
            StudentDaoImpl unknownStaff = new StudentDaoImpl(database, UNKNOWN_ID);

            DataAccessException thrown = assertThrows(DataAccessException.class, () -> unknownStaff.delete(id));

            assertEquals(DataAccessException.class, thrown.getClass(),
                    "a student with no history must not be reported as RecordInUseException");
            SQLException cause = assertInstanceOf(SQLException.class, thrown.getCause());
            assertEquals("23503", cause.getSQLState(), "audit_log.changed_by must reference a staff user");
            assertTrue(students.findById(id).isPresent(), "the delete must be rolled back");
        }

        @Test
        void refusesAStudentBookedIntoASessionAndKeepsTheBooking() throws SQLException {
            long id = insertStudent("Kofi Boateng");
            long tutor = insertReturningId("""
                    INSERT INTO brightpath.tutor (full_name)
                    VALUES ('Mr Ofori')
                    RETURNING tutor_id""");
            long subject = insertReturningId("""
                    INSERT INTO brightpath.subject (subject_name)
                    VALUES (?)
                    RETURNING subject_id""", "Test subject " + UUID.randomUUID());
            execute("""
                    INSERT INTO brightpath.tutor_subject (tutor_id, subject_id, qualification_status, confirmed_by, confirmed_at)
                    VALUES (?, ?, 'CONFIRMED', ?, now())""", tutor, subject, staffUserId);
            long session = insertReturningId("""
                    INSERT INTO brightpath.tutoring_session (tutor_id, subject_id, scheduled_start, duration_minutes)
                    VALUES (?, ?, TIMESTAMPTZ '2030-01-07 10:00 Africa/Accra', 60)
                    RETURNING tutoring_session_id""", tutor, subject);
            execute("INSERT INTO brightpath.session_participant (tutoring_session_id, student_id) VALUES (?, ?)",
                    session, id);

            RecordInUseException thrown = assertThrows(RecordInUseException.class, () -> students.delete(id));

            assertTrue(thrown.getMessage().contains("deactivate"), thrown.getMessage());
            assertTrue(students.findById(id).isPresent(), "the student must still exist");
            assertEquals(1, queryLong("SELECT count(*) FROM brightpath.session_participant WHERE student_id = ?", id));
        }

        @Test
        void removesTheStudentsGuardianLinksButKeepsTheGuardian() throws SQLException {
            long id = insertStudent("Kofi Boateng");
            long guardian = insertReturningId("""
                    INSERT INTO brightpath.guardian (full_name)
                    VALUES ('Mrs Boateng')
                    RETURNING guardian_id""");
            execute("INSERT INTO brightpath.student_guardian (student_id, guardian_id) VALUES (?, ?)", id, guardian);

            assertTrue(students.delete(id));

            assertEquals(0, queryLong("SELECT count(*) FROM brightpath.student_guardian WHERE student_id = ?", id));
            assertEquals(1, queryLong("SELECT count(*) FROM brightpath.guardian WHERE guardian_id = ?", guardian));
        }
    }

    @Nested
    class Deactivate {

        @Test
        void marksTheStudentInactiveAndKeepsTheRecord() throws SQLException {
            long id = insertStudent("Kofi Boateng");

            assertTrue(students.deactivate(id));

            assertEquals(new Student(id, "Kofi Boateng", false), students.findById(id).orElseThrow());
        }

        @Test
        void returnsFalseForAnIdThatDoesNotExist() {
            assertFalse(students.deactivate(UNKNOWN_ID));
        }
    }
}
