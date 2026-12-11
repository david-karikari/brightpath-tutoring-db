package com.brightpath.dao.impl;

import com.brightpath.dao.DataAccessException;
import com.brightpath.dao.DataRuleViolationException;
import com.brightpath.dao.RecordInUseException;
import com.brightpath.model.Tutor;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Nested;
import org.junit.jupiter.api.Test;

import java.sql.SQLException;
import java.util.List;
import java.util.UUID;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertInstanceOf;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** TutorDaoImpl against the PostgreSQL test database; each test is rolled back. */
class TutorDaoIT extends DatabaseTestSupport {

    TutorDaoImpl tutors;

    @BeforeEach
    void createDao() {
        tutors = new TutorDaoImpl(database, staffUserId);
    }

    long insertTutor(String name, Long staffUser) throws SQLException {
        return insertReturningId("""
                INSERT INTO brightpath.tutor (full_name, staff_user_id)
                VALUES (?, ?)
                RETURNING tutor_id""", name, staffUser);
    }

    static String sqlState(DataAccessException thrown) {
        return assertInstanceOf(SQLException.class, thrown.getCause()).getSQLState();
    }

    @Nested
    class Create {

        @Test
        void insertsATutorWithoutAStaffUser() {
            Tutor created = tutors.create(new Tutor("Mr Ofori"));

            assertNotNull(created.getId(), "the database should assign an id");
            assertEquals(new Tutor(created.getId(), "Mr Ofori", null, true),
                    tutors.findById(created.getId()).orElseThrow());
        }

        @Test
        void recordsTheInsertInTheAuditLogUnderTheConfiguredStaffUser() throws SQLException {
            Tutor created = tutors.create(new Tutor("Mr Ofori"));

            assertEquals(1, queryLong("""
                    SELECT count(*)
                    FROM brightpath.audit_log
                    WHERE entity_name = 'tutor'
                      AND entity_key::jsonb = jsonb_build_object('tutor_id', ?::bigint)
                      AND action = 'INSERT'
                      AND changed_by = ?""", created.getId(), staffUserId));
        }

        @Test
        void insertsATutorLinkedToAStaffUser() throws SQLException {
            long tutorLogin = insertStaffUser("TUTOR");

            Tutor created = tutors.create(new Tutor(null, "Mr Ofori", tutorLogin, true));

            assertEquals(tutorLogin, tutors.findById(created.getId()).orElseThrow().getStaffUserId());
        }

        @Test
        void rejectsABlankNameAndInsertsNothing() throws SQLException {
            long before = countTutors();

            assertThrows(IllegalArgumentException.class, () -> tutors.create(new Tutor("")));

            assertEquals(before, countTutors());
        }

        @Test
        void rejectsAStaffUserThatDoesNotExistAndInsertsNothing() throws SQLException {
            long before = countTutors();

            DataAccessException thrown = assertThrows(DataAccessException.class,
                    () -> tutors.create(new Tutor(null, "Mr Ofori", UNKNOWN_ID, true)));

            assertEquals("23503", sqlState(thrown), "foreign_key_violation expected");
            assertEquals("tutor_staff_user_id_fkey",
                    assertInstanceOf(DataRuleViolationException.class, thrown).getConstraintName());
            assertEquals(before, countTutors());
        }

        @Test
        void rejectsAStaffUserAlreadyLinkedToAnotherTutor() throws SQLException {
            long tutorLogin = insertStaffUser("TUTOR");
            insertTutor("Mr Ofori", tutorLogin);
            long before = countTutors();

            DataAccessException thrown = assertThrows(DataAccessException.class,
                    () -> tutors.create(new Tutor(null, "Ms Addo", tutorLogin, true)));

            assertEquals("23505", sqlState(thrown), "unique_violation on tutor.staff_user_id expected");
            assertEquals("tutor_staff_user_id_key",
                    assertInstanceOf(DataRuleViolationException.class, thrown).getConstraintName());
            assertEquals(before, countTutors());
        }
    }

    @Nested
    class Retrieve {

        @Test
        void findsAnExistingTutorById() throws SQLException {
            long id = insertTutor("Mr Ofori", null);

            assertEquals(new Tutor(id, "Mr Ofori", null, true), tutors.findById(id).orElseThrow());
        }

        @Test
        void returnsEmptyForAnIdThatDoesNotExist() {
            assertTrue(tutors.findById(UNKNOWN_ID).isEmpty());
        }

        @Test
        void findAllReturnsEveryTutorOrderedById() throws SQLException {
            long first = insertTutor("Mr Ofori", null);
            long second = insertTutor("Ms Addo", null);

            List<Tutor> all = tutors.findAll();

            assertEquals(countTutors(), all.size(), "every row should be returned");
            assertEquals(List.of(first, second),
                    all.stream().map(Tutor::getId).filter(id -> id >= first).toList());
        }

        @Test
        void findAllReturnsAnEmptyListWhenThereAreNoTutors() throws SQLException {
            execute("DELETE FROM brightpath.tutor");

            assertEquals(List.of(), tutors.findAll());
        }
    }

    @Nested
    class Update {

        @Test
        void savesTheNewNameStaffUserAndActiveFlag() throws SQLException {
            long id = insertTutor("Mr Ofori", null);
            long tutorLogin = insertStaffUser("TUTOR");
            Tutor changed = new Tutor(id, "Mr Ofori-Atta", tutorLogin, false);

            assertTrue(tutors.update(changed));

            assertEquals(changed, tutors.findById(id).orElseThrow());
        }

        @Test
        void canRemoveTheStaffUserLink() throws SQLException {
            long id = insertTutor("Mr Ofori", insertStaffUser("TUTOR"));

            tutors.update(new Tutor(id, "Mr Ofori", null, true));

            assertNull(tutors.findById(id).orElseThrow().getStaffUserId());
        }

        @Test
        void aBlankNameIsRejectedAndTheStoredTutorIsUnchanged() throws SQLException {
            long id = insertTutor("Mr Ofori", null);

            assertThrows(IllegalArgumentException.class, () -> tutors.update(new Tutor(id, "  ", null, false)));

            assertEquals(new Tutor(id, "Mr Ofori", null, true), tutors.findById(id).orElseThrow());
        }

        @Test
        void returnsFalseForAnIdThatDoesNotExistAndCreatesNothing() throws SQLException {
            long before = countTutors();

            assertFalse(tutors.update(new Tutor(UNKNOWN_ID, "Nobody", null, true)));

            assertEquals(before, countTutors());
        }

        @Test
        void aConstraintViolationLeavesTheStoredTutorUnchanged() throws SQLException {
            long takenLogin = insertStaffUser("TUTOR");
            insertTutor("Ms Addo", takenLogin);
            long id = insertTutor("Mr Ofori", null);

            DataAccessException thrown = assertThrows(DataAccessException.class,
                    () -> tutors.update(new Tutor(id, "Mr Ofori-Atta", takenLogin, false)));

            assertEquals("23505", sqlState(thrown));
            assertInstanceOf(DataRuleViolationException.class, thrown);
            assertEquals(new Tutor(id, "Mr Ofori", null, true), tutors.findById(id).orElseThrow());
        }
    }

    @Nested
    class Delete {

        @Test
        void removesATutorWithNoHistory() throws SQLException {
            long id = insertTutor("Mr Ofori", null);

            assertTrue(tutors.delete(id));

            assertTrue(tutors.findById(id).isEmpty());
        }

        @Test
        void returnsFalseForAnIdThatDoesNotExist() {
            assertFalse(tutors.delete(UNKNOWN_ID));
        }

        @Test
        void refusesATutorWithASubjectAndKeepsTheTutorAndTheSubjectLink() throws SQLException {
            long id = insertTutor("Mr Ofori", null);
            long subject = insertReturningId("""
                    INSERT INTO brightpath.subject (subject_name)
                    VALUES (?)
                    RETURNING subject_id""", "Test subject " + UUID.randomUUID());
            execute("""
                    INSERT INTO brightpath.tutor_subject (tutor_id, subject_id, qualification_status)
                    VALUES (?, ?, 'UNVERIFIED')""", id, subject);

            RecordInUseException thrown = assertThrows(RecordInUseException.class, () -> tutors.delete(id));

            assertTrue(thrown.getMessage().contains("deactivate"), thrown.getMessage());
            assertTrue(tutors.findById(id).isPresent(), "the tutor must still exist");
            assertEquals(1, queryLong("SELECT count(*) FROM brightpath.tutor_subject WHERE tutor_id = ?", id));
        }
    }

    @Nested
    class Deactivate {

        @Test
        void marksTheTutorInactiveAndKeepsTheRecord() throws SQLException {
            long id = insertTutor("Mr Ofori", null);

            assertTrue(tutors.deactivate(id));

            assertEquals(new Tutor(id, "Mr Ofori", null, false), tutors.findById(id).orElseThrow());
        }

        @Test
        void returnsFalseForAnIdThatDoesNotExist() {
            assertFalse(tutors.deactivate(UNKNOWN_ID));
        }
    }
}
