package com.brightpath.dao.impl;

import com.brightpath.config.DatabaseConfig;
import com.brightpath.config.RollbackConnections;
import com.brightpath.config.TestDatabase;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.Assumptions;
import org.junit.jupiter.api.BeforeEach;

import java.sql.Connection;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.util.UUID;

/**
 * Base for the DAO integration tests. Each test gets its own transaction on the test database,
 * rolled back afterwards, and its own staff user to record changes under. Tests therefore never
 * see each other's data, never depend on what an earlier run left, and leave nothing behind.
 */
abstract class DatabaseTestSupport {

    /** No row has this id: identity columns start at 1. */
    static final long UNKNOWN_ID = -1;

    RollbackConnections database;
    long staffUserId;

    @BeforeEach
    void openRolledBackTransaction() throws SQLException {
        DatabaseConfig config = TestDatabase.config().orElse(null);
        Assumptions.assumeTrue(config != null,
                "No test database configured: create config/database-test.properties (see docs/TESTING.md)");
        database = new RollbackConnections(config);
        staffUserId = insertStaffUser("MANAGER");
    }

    @AfterEach
    void rollBack() throws SQLException {
        if (database != null) {
            database.close();
        }
    }

    /**
     * Adds a staff user, recorded in the audit log under the test's staff user. The test's own
     * staff user is the first one, so it is recorded as making its own entry, as the seed does.
     */
    long insertStaffUser(String role) throws SQLException {
        if (staffUserId == 0) {
            staffUserId = queryLong("SELECT nextval(pg_get_serial_sequence('brightpath.staff_user', 'staff_user_id'))");
            return insertReturningId("""
                    INSERT INTO brightpath.staff_user (staff_user_id, username, full_name, role)
                    VALUES (?, ?, ?, ?)
                    RETURNING staff_user_id""", staffUserId, "test." + UUID.randomUUID(), "Test Staff", role);
        }
        return insertReturningId("""
                INSERT INTO brightpath.staff_user (username, full_name, role)
                VALUES (?, ?, ?)
                RETURNING staff_user_id""", "test." + UUID.randomUUID(), "Test Staff", role);
    }

    /** Runs an INSERT ... RETURNING as the test's staff user, so audit triggers accept it. */
    long insertReturningId(String sql, Object... parameters) throws SQLException {
        actAsStaffUser();
        try (PreparedStatement statement = prepare(sql, parameters);
             ResultSet row = statement.executeQuery()) {
            row.next();
            return row.getLong(1);
        }
    }

    /** Runs an INSERT, UPDATE or DELETE as the test's staff user. */
    int execute(String sql, Object... parameters) throws SQLException {
        actAsStaffUser();
        try (PreparedStatement statement = prepare(sql, parameters)) {
            return statement.executeUpdate();
        }
    }

    /** Runs a query that returns one number, such as a count. */
    long queryLong(String sql, Object... parameters) throws SQLException {
        try (PreparedStatement statement = prepare(sql, parameters);
             ResultSet row = statement.executeQuery()) {
            row.next();
            return row.getLong(1);
        }
    }

    long countStudents() throws SQLException {
        return queryLong("SELECT count(*) FROM brightpath.student");
    }

    long countTutors() throws SQLException {
        return queryLong("SELECT count(*) FROM brightpath.tutor");
    }

    private void actAsStaffUser() throws SQLException {
        try (PreparedStatement statement = prepare(
                "SELECT set_config('brightpath.staff_user_id', ?, true)", Long.toString(staffUserId))) {
            statement.execute();
        }
    }

    private PreparedStatement prepare(String sql, Object... parameters) throws SQLException {
        Connection connection = database.raw();
        PreparedStatement statement = connection.prepareStatement(sql);
        for (int i = 0; i < parameters.length; i++) {
            statement.setObject(i + 1, parameters[i]);
        }
        return statement;
    }
}
