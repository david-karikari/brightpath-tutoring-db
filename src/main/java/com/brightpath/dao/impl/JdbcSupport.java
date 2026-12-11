package com.brightpath.dao.impl;

import com.brightpath.config.ConnectionProvider;
import com.brightpath.dao.DataAccessException;
import org.postgresql.util.PSQLException;

import java.sql.Connection;
import java.sql.PreparedStatement;
import java.sql.SQLException;

/**
 * Shared JDBC plumbing for the DAOs: opening connections and running writes in a transaction.
 *
 * <p>The schema's audit triggers record who made each change from the session setting
 * {@code brightpath.staff_user_id}, and refuse the change if it is missing. Student changes
 * are audited this way; the {@code tutor} table has no audit trigger, so tutor changes are not.
 * Every write runs in a transaction that sets the setting first, with {@code set_config(..., true)}
 * so the setting ends with the transaction.
 */
final class JdbcSupport {

    private static final String RESTRICT_VIOLATION = "23001";
    private static final String FOREIGN_KEY_VIOLATION = "23503";
    private static final String AUDIT_ACTOR_CONSTRAINT = "audit_log_changed_by_fkey";

    private static final String SET_STAFF_USER = "SELECT set_config('brightpath.staff_user_id', ?, true)";

    private final ConnectionProvider connections;
    private final long staffUserId;

    JdbcSupport(ConnectionProvider connections, long staffUserId) {
        this.connections = connections;
        this.staffUserId = staffUserId;
    }

    /**
     * True if the database refused a delete because other rows still refer to the row:
     * ON DELETE RESTRICT raises restrict_violation, NO ACTION raises foreign_key_violation.
     *
     * <p>A foreign_key_violation on {@code audit_log_changed_by_fkey} is excluded: it comes from the
     * audit trigger when the configured staff user does not exist, not from the row having history.
     */
    static boolean isStillReferenced(SQLException e) {
        if (RESTRICT_VIOLATION.equals(e.getSQLState())) {
            return true;
        }
        return FOREIGN_KEY_VIOLATION.equals(e.getSQLState())
                && !AUDIT_ACTOR_CONSTRAINT.equals(violatedConstraint(e));
    }

    /** The name of the constraint the server reported, if the driver supplied one. */
    private static String violatedConstraint(SQLException e) {
        if (e instanceof PSQLException psql && psql.getServerErrorMessage() != null) {
            return psql.getServerErrorMessage().getConstraint();
        }
        return null;
    }

    @FunctionalInterface
    interface ConnectionWork<R> {
        R apply(Connection connection) throws SQLException;
    }

    /** Runs read-only work on a new connection. */
    <R> R read(String description, ConnectionWork<R> work) {
        try (Connection connection = connections.getConnection()) {
            return work.apply(connection);
        } catch (SQLException e) {
            throw new DataAccessException("Failed to " + description, e);
        }
    }

    /**
     * Runs work in one transaction, as the configured staff user. Commits if it returns,
     * rolls back if it throws. SQL errors reach the caller unchanged, so it can tell them apart.
     */
    <R> R write(ConnectionWork<R> work) throws SQLException {
        try (Connection connection = connections.getConnection()) {
            connection.setAutoCommit(false);
            try {
                try (PreparedStatement statement = connection.prepareStatement(SET_STAFF_USER)) {
                    statement.setString(1, Long.toString(staffUserId));
                    statement.execute();
                }
                R result = work.apply(connection);
                connection.commit();
                return result;
            } catch (SQLException | RuntimeException e) {
                try {
                    connection.rollback();
                } catch (SQLException rollbackFailure) {
                    e.addSuppressed(rollbackFailure);
                }
                throw e;
            }
        }
    }
}
