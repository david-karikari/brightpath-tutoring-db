package com.brightpath.config;

import java.sql.Connection;
import java.sql.SQLException;

/** Supplies a new JDBC connection. The caller closes it. */
@FunctionalInterface
public interface ConnectionProvider {

    Connection getConnection() throws SQLException;
}
