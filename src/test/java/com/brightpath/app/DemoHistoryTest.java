package com.brightpath.app;

import com.brightpath.config.ConnectionProvider;
import com.brightpath.dao.DataAccessException;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;

import java.sql.Connection;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.SQLException;

import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertSame;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.Mockito.doThrow;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.times;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

/**
 * Main's demo-history helper when the database fails part-way: each change is rolled back, never
 * committed, and the original failure is kept, with a failed rollback attached rather than hiding
 * it. MainIT covers the successful path against the test database.
 */
@ExtendWith(MockitoExtension.class)
class DemoHistoryTest {

    static final long TUTOR_ID = 901;
    static final long SUBJECT_ID = 77;

    @Mock
    ConnectionProvider connections;
    @Mock
    Connection connection;
    @Mock
    PreparedStatement statement;
    @Mock
    ResultSet keys;

    Main.DemoHistory history;

    @BeforeEach
    void connect() throws SQLException {
        when(connections.getConnection()).thenReturn(connection);
        when(connection.prepareStatement(anyString())).thenReturn(statement);
        history = new Main.DemoHistory(connections, 1);
    }

    @Test
    void linkingCommitsAndReturnsTheNewSubjectId() throws SQLException {
        when(statement.executeQuery()).thenReturn(keys);
        when(keys.next()).thenReturn(true);
        when(keys.getLong("subject_id")).thenReturn(SUBJECT_ID);

        assertEquals(SUBJECT_ID, history.linkToDemoSubject(TUTOR_ID, "Demo Subject"));

        verify(connection).setAutoCommit(false);
        verify(connection).commit();
        verify(connection, never()).rollback();
        verify(connection).close();
    }

    @Test
    void linkingFailsAndRollsBackWhenNoSubjectIdIsReturned() throws SQLException {
        when(statement.executeQuery()).thenReturn(keys);
        when(keys.next()).thenReturn(false);

        DataAccessException thrown = assertThrows(DataAccessException.class,
                () -> history.linkToDemoSubject(TUTOR_ID, "Demo Subject"));

        assertEquals("Failed to give demo tutor " + TUTOR_ID + " a history", thrown.getMessage());
        assertEquals("The database returned no generated subject_id", thrown.getCause().getMessage());
        verify(statement, never()).executeUpdate();
        verify(connection).rollback();
        verify(connection, never()).commit();
        verify(connection).close();
    }

    @Test
    void aFailedLinkRollsBackTheNewSubjectAndKeepsTheCause() throws SQLException {
        when(statement.executeQuery()).thenReturn(keys);
        when(keys.next()).thenReturn(true);
        when(keys.getLong("subject_id")).thenReturn(SUBJECT_ID);
        SQLException refused = new SQLException("tutor is inactive", "P0001");
        when(statement.executeUpdate()).thenThrow(refused);

        DataAccessException thrown = assertThrows(DataAccessException.class,
                () -> history.linkToDemoSubject(TUTOR_ID, "Demo Subject"));

        assertSame(refused, thrown.getCause());
        verify(connection).rollback();
        verify(connection, never()).commit();
    }

    @Test
    void aFailedRollbackIsAttachedToTheOriginalFailureNotThrownInstead() throws SQLException {
        SQLException refused = new SQLException("insert refused", "23505");
        when(statement.executeQuery()).thenThrow(refused);
        SQLException rollbackFailure = new SQLException("connection lost", "08006");
        doThrow(rollbackFailure).when(connection).rollback();

        DataAccessException thrown = assertThrows(DataAccessException.class,
                () -> history.linkToDemoSubject(TUTOR_ID, "Demo Subject"));

        assertSame(refused, thrown.getCause(), "the original failure must not be replaced by the rollback's");
        assertArrayEquals(new Throwable[] {rollbackFailure}, refused.getSuppressed());
        verify(connection, never()).commit();
    }

    @Test
    void removingCommitsBothDeletes() throws SQLException {
        when(statement.executeUpdate()).thenReturn(1);

        history.removeDemoSubject(TUTOR_ID, SUBJECT_ID);

        verify(statement, times(2)).executeUpdate();
        verify(connection).commit();
        verify(connection, never()).rollback();
        verify(connection).close();
    }

    @Test
    void aFailedRemovalIsRolledBackAndReported() throws SQLException {
        SQLException refused = new SQLException("subject still in use", "23503");
        when(statement.executeUpdate()).thenReturn(1).thenThrow(refused);

        DataAccessException thrown = assertThrows(DataAccessException.class,
                () -> history.removeDemoSubject(TUTOR_ID, SUBJECT_ID));

        assertEquals("Failed to remove demo subject " + SUBJECT_ID, thrown.getMessage());
        assertSame(refused, thrown.getCause());
        verify(connection).rollback();
        verify(connection, never()).commit();
        verify(connection).close();
    }

    @Test
    void anUncheckedFailureIsRolledBackAndPassedOnUnwrapped() throws SQLException {
        IllegalStateException bug = new IllegalStateException("driver bug");
        when(statement.executeUpdate()).thenThrow(bug);

        IllegalStateException thrown = assertThrows(IllegalStateException.class,
                () -> history.removeDemoSubject(TUTOR_ID, SUBJECT_ID));

        assertSame(bug, thrown);
        verify(connection).rollback();
        verify(connection, never()).commit();
        verify(connection).close();
    }
}
