package com.brightpath.app;

import com.brightpath.config.ConnectionProvider;
import com.brightpath.dao.DataAccessException;
import com.brightpath.dao.MonthlyTutorSummaryDao;
import com.brightpath.dao.RecordInUseException;
import com.brightpath.dao.StudentDao;
import com.brightpath.dao.TutorDao;
import com.brightpath.model.MonthlyTutorSummary;
import com.brightpath.model.Student;
import com.brightpath.model.Tutor;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Nested;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.ArgumentCaptor;
import org.mockito.InOrder;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;

import java.io.ByteArrayOutputStream;
import java.io.PrintStream;
import java.math.BigDecimal;
import java.nio.charset.StandardCharsets;
import java.sql.SQLException;
import java.time.LocalDate;
import java.time.YearMonth;
import java.util.List;
import java.util.Optional;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertSame;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyLong;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.inOrder;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.times;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

/**
 * Main's walkthrough steps with mocked DAOs: the order of the steps, that each step works only on
 * the demo record it created, and that a failed step still removes what it created without hiding
 * the original failure. No database is used; MainIT runs the same steps against the test database.
 */
@ExtendWith(MockitoExtension.class)
class MainTest {

    static final long DEMO_ID = 901;
    static final long DEMO_SUBJECT_ID = 77;

    final ByteArrayOutputStream out = new ByteArrayOutputStream();
    final ByteArrayOutputStream err = new ByteArrayOutputStream();
    PrintStream originalOut;
    PrintStream originalErr;

    @BeforeEach
    void captureOutput() {
        originalOut = System.out;
        originalErr = System.err;
        System.setOut(new PrintStream(out, true, StandardCharsets.UTF_8));
        System.setErr(new PrintStream(err, true, StandardCharsets.UTF_8));
    }

    @AfterEach
    void restoreOutput() {
        System.setOut(originalOut);
        System.setErr(originalErr);
    }

    String printed() {
        return out.toString(StandardCharsets.UTF_8);
    }

    String printedErrors() {
        return err.toString(StandardCharsets.UTF_8);
    }

    @Nested
    class StudentWalkthrough {

        @Mock
        StudentDao students;

        Student created;

        @BeforeEach
        void createReturnsADemoStudent() {
            when(students.create(any())).thenAnswer(call -> {
                Student input = call.getArgument(0);
                return new Student(DEMO_ID, input.fullName(), input.active());
            });
        }

        void givenTheStudentExistsUntilDeleted() {
            when(students.findById(DEMO_ID)).thenAnswer(call -> Optional.ofNullable(created));
        }

        @Test
        void createsRenamesDeactivatesAndDeletesOnlyItsOwnDemoStudent() {
            created = new Student(DEMO_ID, "Demo Student", true);
            givenTheStudentExistsUntilDeleted();
            when(students.update(any())).thenReturn(true);
            when(students.findAll()).thenReturn(List.of(created));
            when(students.deactivate(DEMO_ID)).thenReturn(true);
            when(students.delete(DEMO_ID)).thenAnswer(call -> {
                created = null;
                return true;
            });

            Main.showStudentCrud(students);

            ArgumentCaptor<Student> newStudent = ArgumentCaptor.forClass(Student.class);
            ArgumentCaptor<Student> renamed = ArgumentCaptor.forClass(Student.class);
            InOrder order = inOrder(students);
            order.verify(students).create(newStudent.capture());
            order.verify(students).update(renamed.capture());
            order.verify(students).deactivate(DEMO_ID);
            order.verify(students).delete(DEMO_ID);
            verify(students, times(1)).delete(DEMO_ID);

            assertNull(newStudent.getValue().id(), "a new student is created without an id");
            assertTrue(newStudent.getValue().fullName().startsWith("Demo Student (run "));
            assertEquals(DEMO_ID, renamed.getValue().id(), "the rename must keep the demo student's id");
            assertTrue(renamed.getValue().fullName().startsWith("Demo Student, renamed (run "));
            assertTrue(renamed.getValue().active());

            assertTrue(printed().contains("Deleted (no history): true"));
            assertTrue(printed().contains("Found after delete:   false"));
            assertEquals("", printedErrors());
        }

        @Test
        void aFailedStepStillDeletesTheDemoStudentAndRethrows() {
            created = new Student(DEMO_ID, "Demo Student", true);
            givenTheStudentExistsUntilDeleted();
            DataAccessException failure = new DataAccessException("update failed", new SQLException("boom"));
            when(students.update(any())).thenThrow(failure);
            when(students.delete(DEMO_ID)).thenAnswer(call -> {
                created = null;
                return true;
            });

            DataAccessException thrown = assertThrows(DataAccessException.class, () -> Main.showStudentCrud(students));

            assertSame(failure, thrown, "the original failure must reach the caller");
            verify(students).delete(DEMO_ID);
            verify(students, never()).deactivate(DEMO_ID);
        }

        @Test
        void aFailedCleanupIsReportedWithoutHidingTheOriginalFailure() {
            created = new Student(DEMO_ID, "Demo Student", true);
            givenTheStudentExistsUntilDeleted();
            DataAccessException failure = new DataAccessException("update failed", new SQLException("boom"));
            when(students.update(any())).thenThrow(failure);
            when(students.delete(DEMO_ID)).thenThrow(new DataAccessException("delete failed", new SQLException("gone")));

            DataAccessException thrown = assertThrows(DataAccessException.class, () -> Main.showStudentCrud(students));

            assertSame(failure, thrown, "the cleanup failure must not replace the original one");
            assertTrue(printedErrors().contains("Could not remove a demo record: delete failed"));
        }
    }

    @Nested
    class TutorWalkthrough {

        @Mock
        TutorDao tutors;
        @Mock
        Main.DemoHistory history;

        Tutor created;

        @BeforeEach
        void createReturnsADemoTutor() {
            when(tutors.create(any())).thenAnswer(call -> {
                Tutor input = call.getArgument(0);
                created = new Tutor(DEMO_ID, input.fullName(), input.staffUserId(), input.active());
                return created;
            });
            when(tutors.findById(DEMO_ID)).thenAnswer(call -> Optional.ofNullable(created));
        }

        @Test
        void showsARefusedDeleteThenRemovesTheHistoryAndDeletesTheTutor() {
            when(tutors.update(any())).thenReturn(true);
            when(tutors.findAll()).thenReturn(List.of());
            when(tutors.deactivate(DEMO_ID)).thenReturn(true);
            when(history.linkToDemoSubject(eq(DEMO_ID), anyString())).thenReturn(DEMO_SUBJECT_ID);
            when(tutors.delete(DEMO_ID))
                    .thenThrow(new RecordInUseException("tutor " + DEMO_ID + " is in use", new SQLException()))
                    .thenAnswer(call -> {
                        created = null;
                        return true;
                    });

            Main.showTutorCrud(tutors, history);

            ArgumentCaptor<Tutor> renamed = ArgumentCaptor.forClass(Tutor.class);
            InOrder order = inOrder(tutors, history);
            order.verify(tutors).update(renamed.capture());
            order.verify(tutors).deactivate(DEMO_ID);
            order.verify(history).linkToDemoSubject(eq(DEMO_ID), anyString());
            order.verify(tutors).delete(DEMO_ID);
            order.verify(history).removeDemoSubject(DEMO_ID, DEMO_SUBJECT_ID);
            order.verify(tutors).delete(DEMO_ID);
            verify(history, times(1)).removeDemoSubject(DEMO_ID, DEMO_SUBJECT_ID);

            assertEquals(DEMO_ID, renamed.getValue().id(), "the rename must keep the demo tutor's id");
            assertTrue(renamed.getValue().fullName().startsWith("Demo Tutor, renamed (run "));
            assertTrue(printed().contains("Delete refused: tutor " + DEMO_ID + " is in use"));
            assertFalse(printed().contains("Unexpected"));
            assertTrue(printed().contains("Found after delete:        false"));
            assertEquals("", printedErrors());
        }

        @Test
        void aFailureAfterLinkingRemovesTheDemoSubjectAndTheTutor() {
            when(tutors.update(any())).thenReturn(true);
            when(tutors.findAll()).thenReturn(List.of());
            when(tutors.deactivate(DEMO_ID)).thenReturn(true);
            when(history.linkToDemoSubject(eq(DEMO_ID), anyString())).thenReturn(DEMO_SUBJECT_ID);
            DataAccessException failure = new DataAccessException("delete failed", new SQLException("boom"));
            when(tutors.delete(DEMO_ID)).thenThrow(failure).thenAnswer(call -> {
                created = null;
                return true;
            });

            DataAccessException thrown = assertThrows(DataAccessException.class, () -> Main.showTutorCrud(tutors, history));

            assertSame(failure, thrown);
            InOrder order = inOrder(tutors, history);
            order.verify(history).removeDemoSubject(DEMO_ID, DEMO_SUBJECT_ID);
            order.verify(tutors).delete(DEMO_ID);
            assertFalse(tutors.findById(DEMO_ID).isPresent(), "the demo tutor must be gone");
        }

        @Test
        void aFailureBeforeLinkingDeletesOnlyTheTutor() {
            DataAccessException failure = new DataAccessException("update failed", new SQLException("boom"));
            when(tutors.update(any())).thenThrow(failure);
            when(tutors.delete(DEMO_ID)).thenAnswer(call -> {
                created = null;
                return true;
            });

            assertThrows(DataAccessException.class, () -> Main.showTutorCrud(tutors, history));

            verify(history, never()).removeDemoSubject(anyLong(), anyLong());
            verify(tutors).delete(DEMO_ID);
        }
    }

    @Nested
    class MonthlyReport {

        @Mock
        MonthlyTutorSummaryDao report;

        @Test
        void saysSoWhenTheMonthHasNoSessions() {
            when(report.findByMonth(YearMonth.of(2025, 2))).thenReturn(List.of());

            Main.showMonthlyReport(report, YearMonth.of(2025, 2));

            assertTrue(printed().contains("No sessions in 2025-02."));
        }

        @Test
        void printsOneLinePerTutor() {
            when(report.findByMonth(YearMonth.of(2025, 2))).thenReturn(List.of(
                    new MonthlyTutorSummary(LocalDate.of(2025, 2, 1), 1, "Mr Adjei", 5, new BigDecimal("5.00"),
                            6, 1, 2, 0, new BigDecimal("410.00"))));

            Main.showMonthlyReport(report, YearMonth.of(2025, 2));

            String line = printed().lines().filter(l -> l.startsWith("Mr Adjei")).findFirst().orElseThrow();
            assertEquals(List.of("Mr", "Adjei", "5", "5.00", "6", "1", "2", "0", "410.00"),
                    List.of(line.trim().split("\\s+")));
        }
    }

    @Nested
    class ConnectionCheck {

        @Mock
        ConnectionProvider connections;

        @Test
        void aRefusedConnectionIsReportedAsDataAccessException() throws SQLException {
            SQLException refused = new SQLException("connection refused", "08001");
            when(connections.getConnection()).thenThrow(refused);

            DataAccessException thrown = assertThrows(DataAccessException.class, () -> Main.printConnection(connections));

            assertEquals("Failed to connect to the database", thrown.getMessage());
            assertSame(refused, thrown.getCause());
        }
    }

    @Nested
    class RemoveIfLeft {

        @Test
        void deletesOnlyWhenTheRecordIsStillThere() {
            boolean[] deleted = {false};

            Main.removeIfLeft(() -> false, () -> deleted[0] = true);

            assertFalse(deleted[0]);
        }

        @Test
        void reportsAFailedDeleteInsteadOfThrowing() {
            Main.removeIfLeft(() -> true, () -> {
                throw new DataAccessException("still referenced", null);
            });

            assertTrue(printedErrors().contains("Could not remove a demo record: still referenced"));
        }
    }
}
