package com.brightpath.app;

import com.brightpath.config.DatabaseConfig;
import com.brightpath.config.RollbackConnections;
import com.brightpath.config.TestDatabase;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.Assumptions;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

import java.io.ByteArrayOutputStream;
import java.io.PrintStream;
import java.nio.charset.StandardCharsets;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.util.Map;
import java.util.TreeMap;
import java.util.UUID;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;

/**
 * The whole walkthrough against the PostgreSQL test database, inside one transaction that is
 * rolled back afterwards. It checks what Main's documentation promises: no demo rows are left
 * behind, the refused delete really happens, and each run leaves exactly twelve audit entries.
 */
class MainIT {

    RollbackConnections database;
    long staffUserId;

    final ByteArrayOutputStream out = new ByteArrayOutputStream();
    final ByteArrayOutputStream err = new ByteArrayOutputStream();
    PrintStream originalOut;
    PrintStream originalErr;

    @BeforeEach
    void openRolledBackTransaction() throws SQLException {
        DatabaseConfig config = TestDatabase.config().orElse(null);
        Assumptions.assumeTrue(config != null,
                "No test database configured: create config/database-test.properties (see docs/TESTING.md)");
        database = new RollbackConnections(config);
        staffUserId = insertOwnStaffUser();

        originalOut = System.out;
        originalErr = System.err;
        System.setOut(new PrintStream(out, true, StandardCharsets.UTF_8));
        System.setErr(new PrintStream(err, true, StandardCharsets.UTF_8));
    }

    @AfterEach
    void rollBack() throws SQLException {
        if (originalOut != null) {
            System.setOut(originalOut);
            System.setErr(originalErr);
        }
        if (database != null) {
            database.close();
        }
    }

    @Test
    void runsTheWalkthroughAndLeavesNoDemoRowsBehind() throws SQLException {
        long studentsBefore = count("SELECT count(*) FROM brightpath.student");
        long tutorsBefore = count("SELECT count(*) FROM brightpath.tutor");
        long subjectsBefore = count("SELECT count(*) FROM brightpath.subject");
        long linksBefore = count("SELECT count(*) FROM brightpath.tutor_subject");

        Main.run(database, staffUserId);

        assertEquals(studentsBefore, count("SELECT count(*) FROM brightpath.student"), "demo student left behind");
        assertEquals(tutorsBefore, count("SELECT count(*) FROM brightpath.tutor"), "demo tutor left behind");
        assertEquals(subjectsBefore, count("SELECT count(*) FROM brightpath.subject"), "demo subject left behind");
        assertEquals(linksBefore, count("SELECT count(*) FROM brightpath.tutor_subject"), "demo link left behind");

        String printed = out.toString(StandardCharsets.UTF_8);
        assertTrue(printed.contains("Delete refused: "), "the tutor with a history must not be deletable");
        assertTrue(printed.contains("Deleted (no history): true"));
        assertTrue(printed.contains("Deleted (history removed): true"));
        assertTrue(printed.contains("Finished."));
        assertEquals("", err.toString(StandardCharsets.UTF_8), "no cleanup step may fail");
    }

    @Test
    void leavesTheTwelveAuditEntriesItsDocumentationDescribes() throws SQLException {
        Main.run(database, staffUserId);

        Map<String, Long> entries = new TreeMap<>();
        try (PreparedStatement statement = database.raw().prepareStatement("""
                SELECT entity_name, count(*)
                FROM brightpath.audit_log
                WHERE changed_by = ?
                  AND entity_name <> 'staff_user'
                GROUP BY entity_name""")) {
            statement.setLong(1, staffUserId);
            try (ResultSet rows = statement.executeQuery()) {
                while (rows.next()) {
                    entries.put(rows.getString(1), rows.getLong(2));
                }
            }
        }

        assertEquals(Map.of("student", 4L, "tutor", 4L, "subject", 2L, "tutor_subject", 2L), entries,
                "insert, update, deactivate and delete for each demo record; insert and delete for the subject and link");
    }

    long count(String sql) throws SQLException {
        try (PreparedStatement statement = database.raw().prepareStatement(sql);
             ResultSet row = statement.executeQuery()) {
            row.next();
            return row.getLong(1);
        }
    }

    /**
     * Adds a staff user for this test that is recorded as making its own entry, as the seed does,
     * so every change the walkthrough makes can be traced to this test alone.
     */
    long insertOwnStaffUser() throws SQLException {
        long id = count("SELECT nextval(pg_get_serial_sequence('brightpath.staff_user', 'staff_user_id'))");
        try (PreparedStatement actAs = database.raw().prepareStatement(
                "SELECT set_config('brightpath.staff_user_id', ?, true)")) {
            actAs.setString(1, Long.toString(id));
            actAs.execute();
        }
        try (PreparedStatement insert = database.raw().prepareStatement("""
                INSERT INTO brightpath.staff_user (staff_user_id, username, full_name, role)
                VALUES (?, ?, 'Test Staff', 'MANAGER')""")) {
            insert.setLong(1, id);
            insert.setString(2, "test." + UUID.randomUUID());
            insert.executeUpdate();
        }
        return id;
    }
}
