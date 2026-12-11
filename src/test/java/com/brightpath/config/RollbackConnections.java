package com.brightpath.config;

import java.lang.reflect.InvocationTargetException;
import java.lang.reflect.Proxy;
import java.sql.Connection;
import java.sql.SQLException;
import java.sql.Savepoint;

/**
 * Hands the DAOs one real connection whose whole test runs inside a single transaction,
 * which {@link #close()} rolls back. Nothing a test does is ever committed.
 *
 * <p>The DAOs manage their own transactions, so the connection they receive is wrapped:
 * <ul>
 *   <li>{@code setAutoCommit(false)} starts a savepoint instead of a transaction;</li>
 *   <li>{@code commit()} releases the savepoint, keeping the work inside the test transaction;</li>
 *   <li>{@code rollback()} rolls back to the savepoint, undoing only the failed DAO call;</li>
 *   <li>{@code close()} does nothing.</li>
 * </ul>
 * This keeps the DAOs' own commit and rollback paths running unchanged. The schema forbids
 * deleting audit entries and rates, so rolling back is the only way to leave no trace.
 */
public final class RollbackConnections implements ConnectionProvider, AutoCloseable {

    private final Connection connection;
    private final Connection wrapped;
    private Savepoint savepoint;

    public RollbackConnections(DatabaseConfig config) throws SQLException {
        connection = new DatabaseConnection(config).getConnection();
        try {
            TestDatabase.requireTestDatabase(connection);
            connection.setAutoCommit(false);
        } catch (SQLException | RuntimeException e) {
            connection.close();
            throw e;
        }
        wrapped = (Connection) Proxy.newProxyInstance(Connection.class.getClassLoader(),
                new Class<?>[] {Connection.class}, (proxy, method, args) -> {
                    switch (method.getName()) {
                        case "close":
                            return null;
                        case "setAutoCommit":
                            if (!(Boolean) args[0]) {
                                savepoint = connection.setSavepoint();
                            }
                            return null;
                        case "commit":
                            releaseSavepoint();
                            return null;
                        case "rollback":
                            if (args == null && savepoint != null) {
                                connection.rollback(savepoint);
                                savepoint = null;
                                return null;
                            }
                            break;
                        default:
                            break;
                    }
                    try {
                        return method.invoke(connection, args);
                    } catch (InvocationTargetException e) {
                        throw e.getCause();
                    }
                });
    }

    /** The connection the DAOs use. */
    @Override
    public Connection getConnection() {
        return wrapped;
    }

    /** The underlying connection, for setting up fixtures and checking results inside the same transaction. */
    public Connection raw() {
        return connection;
    }

    /** Rolls back everything the test did and closes the connection. */
    @Override
    public void close() throws SQLException {
        try {
            connection.rollback();
        } finally {
            connection.close();
        }
    }

    private void releaseSavepoint() throws SQLException {
        if (savepoint != null) {
            connection.releaseSavepoint(savepoint);
            savepoint = null;
        }
    }
}
