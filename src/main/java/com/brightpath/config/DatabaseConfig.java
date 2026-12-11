package com.brightpath.config;

import java.io.IOException;
import java.io.InputStream;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Map;
import java.util.Properties;

/**
 * Connection settings, read from a properties file and overridden by environment variables.
 * The password may be left empty: the PostgreSQL driver then reads the user's pgpass file.
 */
public record DatabaseConfig(String url, String user, String password, long staffUserId) {

    public static final Path DEFAULT_FILE = Path.of("config", "database.properties");

    public static DatabaseConfig load(Path file) {
        return load(file, System.getenv());
    }

    static DatabaseConfig load(Path file, Map<String, String> environment) {
        Properties properties = new Properties();
        if (Files.exists(file)) {
            try (InputStream in = Files.newInputStream(file)) {
                properties.load(in);
            } catch (IOException e) {
                throw new IllegalStateException("Cannot read database configuration from " + file, e);
            }
        }

        String url = setting(properties, environment, "db.url", "BRIGHTPATH_DB_URL");
        String user = setting(properties, environment, "db.user", "BRIGHTPATH_DB_USER");
        String password = setting(properties, environment, "db.password", "BRIGHTPATH_DB_PASSWORD");
        String staffUserId = setting(properties, environment, "app.staff-user-id", "BRIGHTPATH_STAFF_USER_ID");

        if (url == null || user == null || staffUserId == null) {
            throw new IllegalStateException("Database configuration is incomplete: set db.url, db.user and "
                    + "app.staff-user-id in " + file + " or as environment variables (see "
                    + "config/database.properties.example)");
        }
        return new DatabaseConfig(url, user, password, parseStaffUserId(staffUserId));
    }

    private static long parseStaffUserId(String value) {
        try {
            return Long.parseLong(value);
        } catch (NumberFormatException e) {
            throw new IllegalStateException("app.staff-user-id must be a staff user's numeric id, not '"
                    + value + "'", e);
        }
    }

    private static String setting(Properties properties, Map<String, String> environment,
                                  String key, String environmentVariable) {
        String value = environment.get(environmentVariable);
        if (value == null || value.isBlank()) {
            value = properties.getProperty(key);
        }
        return value == null || value.isBlank() ? null : value.trim();
    }

    @Override
    public String toString() {
        return "DatabaseConfig[url=" + url + ", user=" + user + ", staffUserId=" + staffUserId + "]";
    }
}
