package com.brightpath.config;

import java.sql.Connection;
import java.sql.DriverManager;
import java.sql.SQLException;
import java.util.Properties;

/** Opens connections to the Bright Path PostgreSQL database through the PostgreSQL JDBC driver. */
public class DatabaseConnection implements ConnectionProvider {

    private final DatabaseConfig config;

    public DatabaseConnection(DatabaseConfig config) {
        this.config = config;
    }

    @Override
    public Connection getConnection() throws SQLException {
        Properties properties = new Properties();
        properties.setProperty("user", config.user());
        if (config.password() != null) {
            properties.setProperty("password", config.password());
        }
        properties.setProperty("ApplicationName", "brightpath-jdbc");
        return DriverManager.getConnection(config.url(), properties);
    }
}
