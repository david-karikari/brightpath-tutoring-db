package com.brightpath.dao.impl;

import com.brightpath.config.ConnectionProvider;
import com.brightpath.dao.DataAccessException;
import com.brightpath.dao.RecordInUseException;
import com.brightpath.model.Tutor;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.NullAndEmptySource;
import org.junit.jupiter.params.provider.ValueSource;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;

import java.sql.Connection;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.SQLException;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertSame;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.verifyNoInteractions;
import static org.mockito.Mockito.when;

/** Input checks and error translation in TutorDaoImpl, without a database. */
@ExtendWith(MockitoExtension.class)
class TutorDaoImplTest {

    @Mock
    ConnectionProvider connections;
    @Mock
    Connection connection;
    @Mock
    PreparedStatement statement;
    @Mock
    ResultSet noRows;

    @ParameterizedTest(name = "name [{0}]")
    @NullAndEmptySource
    @ValueSource(strings = {"   ", "\t"})
    void createRejectsAMissingNameWithoutTouchingTheDatabase(String name) {
        TutorDaoImpl tutors = new TutorDaoImpl(connections, 1);

        assertThrows(IllegalArgumentException.class, () -> tutors.create(new Tutor(name)));

        verifyNoInteractions(connections);
    }

    @Test
    void updateRejectsATutorWithoutAnIdWithoutTouchingTheDatabase() {
        TutorDaoImpl tutors = new TutorDaoImpl(connections, 1);

        assertThrows(IllegalArgumentException.class, () -> tutors.update(new Tutor("Ms Bonsu")));

        verifyNoInteractions(connections);
    }

    @Test
    void updateRejectsABlankNameWithoutTouchingTheDatabase() {
        TutorDaoImpl tutors = new TutorDaoImpl(connections, 1);

        assertThrows(IllegalArgumentException.class, () -> tutors.update(new Tutor(5L, " ", null, true)));

        verifyNoInteractions(connections);
    }

    @Test
    void connectionFailureOnWriteIsReportedAsDataAccessException() throws SQLException {
        SQLException refused = new SQLException("connection refused", "08001");
        when(connections.getConnection()).thenThrow(refused);

        DataAccessException thrown = assertThrows(DataAccessException.class,
                () -> new TutorDaoImpl(connections, 1).create(new Tutor("Ms Bonsu")));

        assertEquals(DataAccessException.class, thrown.getClass(), "must not be reported as RecordInUseException");
        assertSame(refused, thrown.getCause());
    }

    @Test
    void deleteRefusedByAForeignKeyBecomesRecordInUseException() throws SQLException {
        SQLException refusal = new SQLException("violates foreign key constraint", "23503");
        givenDeleteFailsWith(refusal);

        RecordInUseException thrown = assertThrows(RecordInUseException.class,
                () -> new TutorDaoImpl(connections, 1).delete(3));

        assertSame(refusal, thrown.getCause());
        verify(connection).rollback();
    }

    @Test
    void otherDeleteFailuresStayGeneralDataAccessExceptions() throws SQLException {
        SQLException failure = new SQLException("deadlock detected", "40P01");
        givenDeleteFailsWith(failure);

        DataAccessException thrown = assertThrows(DataAccessException.class,
                () -> new TutorDaoImpl(connections, 1).delete(3));

        assertEquals(DataAccessException.class, thrown.getClass(), "must not be reported as RecordInUseException");
        assertSame(failure, thrown.getCause());
    }

    @Test
    void createWithNoGeneratedKeyFailsAndIsRolledBack() throws SQLException {
        when(connections.getConnection()).thenReturn(connection);
        when(connection.prepareStatement(anyString())).thenReturn(statement);
        when(statement.executeQuery()).thenReturn(noRows);
        when(noRows.next()).thenReturn(false);
        Tutor tutor = new Tutor("Ms Bonsu");

        DataAccessException thrown = assertThrows(DataAccessException.class,
                () -> new TutorDaoImpl(connections, 1).create(tutor));

        assertEquals("The database returned no generated tutor_id", thrown.getCause().getMessage());
        assertNull(tutor.getId(), "no id may be set when none was returned");
        verify(connection).rollback();
        verify(connection, never()).commit();
    }

    private void givenDeleteFailsWith(SQLException failure) throws SQLException {
        when(connections.getConnection()).thenReturn(connection);
        when(connection.prepareStatement(anyString())).thenReturn(statement);
        when(statement.executeUpdate()).thenThrow(failure);
    }
}
