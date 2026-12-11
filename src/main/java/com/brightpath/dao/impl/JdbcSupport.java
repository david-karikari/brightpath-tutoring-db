package com.brightpath.dao.impl;

import com.brightpath.config.ConnectionProvider;
import com.brightpath.dao.DataAccessException;
import com.brightpath.dao.DataRuleViolationException;
import org.postgresql.util.PSQLException;

import java.sql.Connection;
import java.sql.PreparedStatement;
import java.sql.SQLException;

/**
 * Shared JDBC plumbing for the DAOs: opening connections and running writes in a transaction.
 *
 * <p>The schema's audit triggers record who made each change from the session setting
 * {@code brightpath.staff_user_id}, and refuse the change if it is missing. Student and tutor
 * changes are both audited this way. Every write runs in a transaction that sets the setting first, with {@code set_config(..., true)}
 * so the setting ends with the transaction.
 */
final class JdbcSupport {

    private static final String RESTRICT_VIOLATION = "23001";
    private static final String FOREIGN_KEY_VIOLATION = "23503";
    private static final String AUDIT_ACTOR_CONSTRAINT = "audit_log_changed_by_fkey";
    private static final String INTEGRITY_VIOLATION_CLASS = "23";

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

    /**
     * True if the database refused the change because it breaks a data rule: any integrity
     * constraint (SQLSTATE class 23). As above, an unknown staff user in the audit trigger is a
     * configuration problem, not a data rule.
     *
     * <p>A trigger's RAISE EXCEPTION (P0001) is not counted: no student or tutor rule uses one, and
     * the audit trigger raises P0001 for a missing staff user, which is a configuration problem.
     */
    static boolean breaksDataRule(SQLException e) {
        String state = e.getSQLState();
        if (state == null || AUDIT_ACTOR_CONSTRAINT.equals(violatedConstraint(e))) {
            return false;
        }
        return state.startsWith(INTEGRITY_VIOLATION_CLASS);
    }

    /**
     * The exception for a failed write: {@link DataRuleViolationException}, with the server's
     * explanation, when the data breaks a rule; otherwise a plain {@link DataAccessException}.
     */
    static DataAccessException failure(String description, SQLException e) {
        if (breaksDataRule(e)) {
            return new DataRuleViolationException(description + ": " + serverMessage(e), violatedConstraint(e), e);
        }
        return new DataAccessException(description, e);
    }

    /** The server's own message without the driver's "ERROR:" prefix and details, if available. */
    private static String serverMessage(SQLException e) {
        if (e instanceof PSQLException psql && psql.getServerErrorMessage() != null
                && psql.getServerErrorMessage().getMessage() != null) {
            return psql.getServerErrorMessage().getMessage();
        }
        return e.getMessage();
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
