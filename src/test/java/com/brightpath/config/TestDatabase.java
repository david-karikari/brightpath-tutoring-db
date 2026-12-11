package com.brightpath.config;

import java.nio.file.Files;
import java.nio.file.Path;
import java.sql.Connection;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.util.HashMap;
import java.util.Map;
import java.util.Optional;

/**
 * Settings for the integration-test database.
 *
 * <p>They come from {@code config/database-test.properties} or the {@code BRIGHTPATH_TEST_DB_*}
 * environment variables. The production variables ({@code BRIGHTPATH_DB_*}) are deliberately
 * ignored, so a shell configured for the real database cannot redirect the tests to it.
 */
public final class TestDatabase {

    public static final Path FILE = Path.of("config", "database-test.properties");

    /** The tests create their own staff user in each transaction; this value is never used. */
    private static final String UNUSED_STAFF_USER_ID = "0";

    private TestDatabase() {
    }

    /** The test database settings, or empty if none are configured. */
    public static Optional<DatabaseConfig> config() {
        Map<String, String> environment = new HashMap<>();
        copy("BRIGHTPATH_TEST_DB_URL", "BRIGHTPATH_DB_URL", environment);
        copy("BRIGHTPATH_TEST_DB_USER", "BRIGHTPATH_DB_USER", environment);
        copy("BRIGHTPATH_TEST_DB_PASSWORD", "BRIGHTPATH_DB_PASSWORD", environment);
        if (!Files.exists(FILE) && !environment.containsKey("BRIGHTPATH_DB_URL")) {
            return Optional.empty();
        }
        environment.put("BRIGHTPATH_STAFF_USER_ID", UNUSED_STAFF_USER_ID);
        return Optional.of(DatabaseConfig.load(FILE, environment));
    }

    /**
     * Fails unless the connection is to a database whose name ends in {@code _test}.
     * Run before any test touches the database.
     */
    public static void requireTestDatabase(Connection connection) throws SQLException {
        try (PreparedStatement statement = connection.prepareStatement("SELECT current_database()");
             ResultSet row = statement.executeQuery()) {
            row.next();
            String name = row.getString(1);
            if (!name.endsWith("_test")) {
                throw new IllegalStateException("Refusing to run integration tests against database '" + name
                        + "': the test database's name must end in _test (see docs/TESTING.md)");
            }
        }
    }

    private static void copy(String from, String to, Map<String, String> environment) {
        String value = System.getenv(from);
        if (value != null && !value.isBlank()) {
            environment.put(to, value);
        }
    }
}
