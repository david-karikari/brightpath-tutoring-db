package com.brightpath.dao.impl;

import com.brightpath.config.DatabaseConfig;
import com.brightpath.config.DatabaseConnection;
import com.brightpath.config.TestDatabase;
import com.brightpath.dao.DataAccessException;
import com.brightpath.model.Tutor;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

import java.sql.Connection;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.SQLException;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.junit.jupiter.api.Assumptions.assumeTrue;

/**
 * The DAOs with real connections, so their own commits and rollbacks reach PostgreSQL.
 * The other integration tests wrap every DAO call in a rolled-back transaction and so cannot show this.
 *
 * <p>These tests use tutors because the tutor table has no audit trigger: a tutor they create
 * and then delete leaves nothing behind. The cleanup runs in {@code finally}.
 */
class RealTransactionIT {

    DatabaseConnection connections;
    TutorDaoImpl tutors;

    @BeforeEach
    void connectToTheTestDatabase() throws SQLException {
        DatabaseConfig config = TestDatabase.config().orElse(null);
        assumeTrue(config != null,
                "No test database configured: create config/database-test.properties (see docs/TESTING.md)");
        connections = new DatabaseConnection(config);
        try (Connection connection = connections.getConnection()) {
            TestDatabase.requireTestDatabase(connection);
        }
        tutors = new TutorDaoImpl(connections, 0);
    }

    @Test
    void aCreatedTutorIsCommittedAndVisibleToOtherConnections() throws SQLException {
        Tutor created = tutors.create(new Tutor("Mr Commit-Check"));
        try {
            assertEquals(1, countTutorsWithIdFromAnotherConnection(created.getId()));
        } finally {
            assertTrue(tutors.delete(created.getId()), "cleanup: the tutor created by this test must be deleted");
        }
        assertEquals(0, countTutorsWithIdFromAnotherConnection(created.getId()));
    }

    /**
     * A failed write leaves no row behind on a real connection. This cannot show that
     * {@code JdbcSupport} calls {@code rollback()}: PostgreSQL discards a failed statement's work
     * in any case. The rollback call itself is checked in {@code JdbcSupportTest}.
     */
    @Test
    void aFailedWriteLeavesNothingCommitted() throws SQLException {
        long before = countAllTutorsFromAnotherConnection();

        assertThrows(DataAccessException.class,
                () -> tutors.create(new Tutor(null, "Mr Rollback-Check", DatabaseTestSupport.UNKNOWN_ID, true)));

        assertEquals(before, countAllTutorsFromAnotherConnection());
    }

    private long countTutorsWithIdFromAnotherConnection(long id) throws SQLException {
        try (Connection connection = connections.getConnection();
             PreparedStatement statement = connection.prepareStatement(
                     "SELECT count(*) FROM brightpath.tutor WHERE tutor_id = ?")) {
            statement.setLong(1, id);
            try (ResultSet row = statement.executeQuery()) {
                row.next();
                return row.getLong(1);
            }
        }
    }

    private long countAllTutorsFromAnotherConnection() throws SQLException {
        try (Connection connection = connections.getConnection();
             PreparedStatement statement = connection.prepareStatement("SELECT count(*) FROM brightpath.tutor");
             ResultSet row = statement.executeQuery()) {
            row.next();
            return row.getLong(1);
        }
    }
}
