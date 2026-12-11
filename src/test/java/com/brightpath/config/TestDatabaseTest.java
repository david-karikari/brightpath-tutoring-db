package com.brightpath.config;

import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;

import java.sql.Connection;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.SQLException;

import static org.junit.jupiter.api.Assertions.assertDoesNotThrow;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.mockito.Mockito.when;

/** The guard that keeps the integration tests away from any database not named *_test. */
@ExtendWith(MockitoExtension.class)
class TestDatabaseTest {

    @Mock
    Connection connection;
    @Mock
    PreparedStatement statement;
    @Mock
    ResultSet row;

    @Test
    void refusesTheProductionDatabase() throws SQLException {
        givenCurrentDatabase("brightpath_tutoring");

        IllegalStateException thrown = assertThrows(IllegalStateException.class,
                () -> TestDatabase.requireTestDatabase(connection));

        assertTrue(thrown.getMessage().contains("brightpath_tutoring"), thrown.getMessage());
    }

    @Test
    void acceptsADatabaseNamedForTesting() throws SQLException {
        givenCurrentDatabase("brightpath_tutoring_test");

        assertDoesNotThrow(() -> TestDatabase.requireTestDatabase(connection));
    }

    private void givenCurrentDatabase(String name) throws SQLException {
        when(connection.prepareStatement("SELECT current_database()")).thenReturn(statement);
        when(statement.executeQuery()).thenReturn(row);
        when(row.next()).thenReturn(true);
        when(row.getString(1)).thenReturn(name);
    }
}
