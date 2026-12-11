package com.brightpath.dao.impl;

import com.brightpath.config.ConnectionProvider;
import com.brightpath.dao.DataAccessException;
import com.brightpath.dao.DataRuleViolationException;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.CsvSource;
import org.mockito.InOrder;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import org.postgresql.util.PSQLException;
import org.postgresql.util.ServerErrorMessage;

import java.sql.Connection;
import java.sql.PreparedStatement;
import java.sql.SQLException;

import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertInstanceOf;
import static org.junit.jupiter.api.Assertions.assertSame;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.Mockito.doThrow;
import static org.mockito.Mockito.inOrder;
import static org.mockito.Mockito.lenient;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

/** Transaction handling in JdbcSupport, against mocked JDBC objects (no database needed). */
@ExtendWith(MockitoExtension.class)
class JdbcSupportTest {

    private static final long STAFF_USER_ID = 42;

    @Mock
    ConnectionProvider connections;
    @Mock
    Connection connection;
    @Mock
    PreparedStatement setStaffUser;

    JdbcSupport jdbc;

    @BeforeEach
    void setUp() throws SQLException {
        lenient().when(connections.getConnection()).thenReturn(connection);
        jdbc = new JdbcSupport(connections, STAFF_USER_ID);
    }

    @Test
    void writeRecordsTheStaffUserThenRunsTheWorkThenCommits() throws SQLException {
        when(connection.prepareStatement(anyString())).thenReturn(setStaffUser);

        String result = jdbc.write(c -> "done");

        assertEquals("done", result);
        InOrder order = inOrder(connection, setStaffUser);
        order.verify(connection).setAutoCommit(false);
        order.verify(connection).prepareStatement("SELECT set_config('brightpath.staff_user_id', ?, true)");
        order.verify(setStaffUser).setString(1, "42");
        order.verify(setStaffUser).execute();
        order.verify(connection).commit();
        order.verify(connection).close();
        verify(connection, never()).rollback();
    }

    @Test
    void writeRollsBackAndRethrowsTheSqlExceptionUnchanged() throws SQLException {
        when(connection.prepareStatement(anyString())).thenReturn(setStaffUser);
        SQLException failure = new SQLException("insert failed", "23505");

        SQLException thrown = assertThrows(SQLException.class, () -> jdbc.write(c -> {
            throw failure;
        }));

        assertSame(failure, thrown);
        verify(connection).rollback();
        verify(connection, never()).commit();
        verify(connection).close();
    }

    @Test
    void writeRollsBackOnARuntimeException() throws SQLException {
        when(connection.prepareStatement(anyString())).thenReturn(setStaffUser);
        IllegalStateException failure = new IllegalStateException("bug in the work");

        IllegalStateException thrown = assertThrows(IllegalStateException.class, () -> jdbc.write(c -> {
            throw failure;
        }));

        assertSame(failure, thrown);
        verify(connection).rollback();
        verify(connection, never()).commit();
    }

    @Test
    void writeRollsBackWhenTheCommitFails() throws SQLException {
        when(connection.prepareStatement(anyString())).thenReturn(setStaffUser);
        SQLException commitFailure = new SQLException("serialization failure", "40001");
        doThrow(commitFailure).when(connection).commit();

        SQLException thrown = assertThrows(SQLException.class, () -> jdbc.write(c -> "done"));

        assertSame(commitFailure, thrown);
        verify(connection).rollback();
    }

    @Test
    void writeKeepsTheOriginalFailureWhenTheRollbackAlsoFails() throws SQLException {
        when(connection.prepareStatement(anyString())).thenReturn(setStaffUser);
        SQLException failure = new SQLException("insert failed", "23503");
        SQLException rollbackFailure = new SQLException("connection lost", "08006");
        doThrow(rollbackFailure).when(connection).rollback();

        SQLException thrown = assertThrows(SQLException.class, () -> jdbc.write(c -> {
            throw failure;
        }));

        assertSame(failure, thrown, "the cause of the failure must not be replaced by the rollback error");
        assertArrayEquals(new Throwable[] {rollbackFailure}, thrown.getSuppressed());
    }

    @Test
    void readWrapsSqlExceptionsWithADescriptionAndKeepsTheCause() throws SQLException {
        SQLException failure = new SQLException("relation does not exist", "42P01");

        DataAccessException thrown = assertThrows(DataAccessException.class, () -> jdbc.read("list students", c -> {
            throw failure;
        }));

        assertEquals("Failed to list students", thrown.getMessage());
        assertSame(failure, thrown.getCause());
        verify(connection).close();
    }

    @Test
    void readRunsWithoutATransaction() throws SQLException {
        Integer result = jdbc.read("count", c -> 3);

        assertEquals(3, result);
        verify(connection, never()).setAutoCommit(false);
        verify(connection, never()).commit();
        verify(connection).close();
    }

    @ParameterizedTest(name = "SQLSTATE {0} -> still referenced: {1}")
    @CsvSource(nullValues = "null", value = {
            "23001, true",    // restrict_violation: ON DELETE RESTRICT
            "23503, true",    // foreign_key_violation: NO ACTION
            "23505, false",   // unique_violation
            "08006, false",   // connection failure
            "null, false"})
    void recognisesOnlyForeignKeyRefusalsAsStillReferenced(String sqlState, boolean expected) {
        assertEquals(expected, JdbcSupport.isStillReferenced(new SQLException("failure", sqlState)));
    }

    @ParameterizedTest(name = "23503 on {0} -> still referenced: {1}")
    @CsvSource({
            "session_participant_student_id_fkey, true",  // the row really is referenced
            "audit_log_changed_by_fkey, false"})          // the configured staff user does not exist
    void aForeignKeyFailureFromTheAuditActorIsNotTreatedAsHistory(String constraint, boolean expected) {
        PSQLException failure = new PSQLException(new ServerErrorMessage(
                "SERROR\0C23503\0Mviolates foreign key constraint\0n" + constraint + "\0"));

        assertEquals(expected, JdbcSupport.isStillReferenced(failure));
    }

    @ParameterizedTest(name = "SQLSTATE {0} -> breaks a data rule: {1}")
    @CsvSource({
            "23505, true",    // unique_violation
            "23514, true",    // check_violation
            "23P01, true",    // exclusion_violation (double booking)
            "23503, true",    // foreign_key_violation
            "P0001, false",   // a trigger's RAISE EXCEPTION, e.g. the audit trigger's missing staff user
            "40P01, false",   // deadlock
            "08006, false",   // connection failure
            "null, false"})
    void recognisesIntegrityAndTriggerRefusalsAsDataRuleViolations(String sqlState, boolean expected) {
        assertEquals(expected, JdbcSupport.breaksDataRule(new SQLException("failure", sqlState)));
    }

    @Test
    void aDataRuleFailureCarriesTheServerMessageAndConstraint() {
        PSQLException refusal = new PSQLException(new ServerErrorMessage(
                "SERROR\0C23505\0Mduplicate key value violates unique constraint \"tutor_staff_user_id_key\"\0ntutor_staff_user_id_key\0"));

        DataAccessException translated = JdbcSupport.failure("Failed to update tutor 3", refusal);

        DataRuleViolationException rule = assertInstanceOf(DataRuleViolationException.class, translated);
        assertEquals("Failed to update tutor 3: duplicate key value violates unique constraint \"tutor_staff_user_id_key\"",
                rule.getMessage());
        assertEquals("tutor_staff_user_id_key", rule.getConstraintName());
        assertSame(refusal, rule.getCause());
    }

    @Test
    void anUnknownAuditActorAndOtherFailuresStayPlainDataAccessExceptions() {
        PSQLException unknownActor = new PSQLException(new ServerErrorMessage(
                "SERROR\0C23503\0Mviolates foreign key constraint\0naudit_log_changed_by_fkey\0"));
        SQLException deadlock = new SQLException("deadlock detected", "40P01");

        assertEquals(DataAccessException.class, JdbcSupport.failure("Failed to create student", unknownActor).getClass());
        DataAccessException plain = JdbcSupport.failure("Failed to create student", deadlock);
        assertEquals(DataAccessException.class, plain.getClass());
        assertEquals("Failed to create student", plain.getMessage());
        assertSame(deadlock, plain.getCause());
    }
}
