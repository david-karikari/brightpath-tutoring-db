package com.brightpath.app;

import com.brightpath.config.ConnectionProvider;
import com.brightpath.config.DatabaseConfig;
import com.brightpath.config.DatabaseConnection;
import com.brightpath.dao.DataAccessException;
import com.brightpath.dao.MonthlyTutorSummaryDao;
import com.brightpath.dao.RecordInUseException;
import com.brightpath.dao.StudentDao;
import com.brightpath.dao.TutorDao;
import com.brightpath.dao.impl.MonthlyTutorSummaryDaoImpl;
import com.brightpath.dao.impl.StudentDaoImpl;
import com.brightpath.dao.impl.TutorDaoImpl;
import com.brightpath.model.MonthlyTutorSummary;
import com.brightpath.model.Student;
import com.brightpath.model.Tutor;

import java.sql.Connection;
import java.sql.DatabaseMetaData;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.time.LocalDateTime;
import java.time.YearMonth;
import java.time.format.DateTimeFormatter;
import java.util.List;
import java.util.function.BooleanSupplier;

/**
 * Walks through create, read, update, deactivate and delete for students and tutors.
 *
 * <p>It works only on records it creates itself, each named "Demo ... (run &lt;time&gt;)", and
 * never reads by, changes or deletes a seeded id. To show a refused delete it gives its own demo
 * tutor a history (an UNVERIFIED link to a demo subject), shows the refusal, then removes the
 * link, the subject and the tutor. Every run therefore leaves no business rows behind and can be
 * repeated. It does leave twelve permanent {@code audit_log} entries (four each for the demo student
 * and tutor, two each for the demo subject and link), because the audit log can never be changed.
 *
 * <p>It ends by printing the monthly management report for February 2025, read from the view
 * {@code monthly_tutor_summary}.
 */
public final class Main {

    private static final YearMonth REPORT_MONTH = YearMonth.of(2025, 2);

    private static final String RUN = LocalDateTime.now().format(DateTimeFormatter.ofPattern("yyyy-MM-dd HH:mm:ss"));

    private Main() {
    }

    public static void main(String[] args) {
        DatabaseConfig config = DatabaseConfig.load(DatabaseConfig.DEFAULT_FILE);

        try {
            run(new DatabaseConnection(config), config.staffUserId());
        } catch (DataAccessException e) {
            System.err.println("Failed: " + e.getMessage());
            if (e.getCause() != null) {
                System.err.println("Cause: " + e.getCause().getMessage());
            }
            System.exit(1);
        }
    }

    /** Runs the whole walkthrough, recording every change under the given staff user. */
    static void run(ConnectionProvider database, long staffUserId) {
        printConnection(database);
        showStudentCrud(new StudentDaoImpl(database, staffUserId));
        showTutorCrud(new TutorDaoImpl(database, staffUserId), new DemoHistory(database, staffUserId));
        showMonthlyReport(new MonthlyTutorSummaryDaoImpl(database), REPORT_MONTH);
        System.out.println();
        System.out.println("Finished.");
    }

    static void printConnection(ConnectionProvider database) {
        heading("Connection");
        try (Connection connection = database.getConnection()) {
            DatabaseMetaData meta = connection.getMetaData();
            System.out.println("Connected to " + meta.getURL() + " as " + meta.getUserName());
            System.out.println(meta.getDatabaseProductName() + " " + meta.getDatabaseProductVersion()
                    + ", driver " + meta.getDriverName() + " " + meta.getDriverVersion());
        } catch (SQLException e) {
            throw new DataAccessException("Failed to connect to the database", e);
        }
    }

    static void showStudentCrud(StudentDao students) {
        heading("Students");
        Student demo = students.create(new Student("Demo Student (run " + RUN + ")"));
        try {
            System.out.println("Created:          " + demo);
            System.out.println("Found by id:      " + students.findById(demo.id()).orElseThrow());

            Student renamed = new Student(demo.id(), "Demo Student, renamed (run " + RUN + ")", demo.active());
            System.out.println("Updated:          " + students.update(renamed));
            System.out.println("After update:     " + students.findById(demo.id()).orElseThrow());

            System.out.println("All students:     " + students.findAll().size() + " records, including the demo student");

            System.out.println("Deactivated:      " + students.deactivate(demo.id()));
            System.out.println("After deactivate: " + students.findById(demo.id()).orElseThrow());

            System.out.println("Deleted (no history): " + students.delete(demo.id()));
            System.out.println("Found after delete:   " + students.findById(demo.id()).isPresent());
        } finally {
            removeIfLeft(() -> students.findById(demo.id()).isPresent(), () -> students.delete(demo.id()));
        }
    }

    static void showTutorCrud(TutorDao tutors, DemoHistory history) {
        heading("Tutors");
        Tutor demo = tutors.create(new Tutor("Demo Tutor (run " + RUN + ")"));
        Long subjectId = null;
        try {
            System.out.println("Created:          " + demo);
            System.out.println("Found by id:      " + tutors.findById(demo.id()).orElseThrow());

            Tutor renamed = new Tutor(demo.id(), "Demo Tutor, renamed (run " + RUN + ")", demo.staffUserId(), demo.active());
            System.out.println("Updated:          " + tutors.update(renamed));
            System.out.println("After update:     " + tutors.findById(demo.id()).orElseThrow());

            System.out.println("All tutors:       " + tutors.findAll().size() + " records, including the demo tutor");

            System.out.println("Deactivated:      " + tutors.deactivate(demo.id()));
            System.out.println("After deactivate: " + tutors.findById(demo.id()).orElseThrow());

            subjectId = history.linkToDemoSubject(demo.id(), "Demo Subject (run " + RUN + ")");
            System.out.println("Gave the demo tutor a history: an UNVERIFIED link to demo subject " + subjectId);
            try {
                tutors.delete(demo.id());
                System.out.println("  Unexpected: the delete succeeded");
            } catch (RecordInUseException e) {
                System.out.println("  Delete refused: " + e.getMessage());
            }
            System.out.println("  Still there:    " + tutors.findById(demo.id()).orElseThrow());

            history.removeDemoSubject(demo.id(), subjectId);
            subjectId = null;
            System.out.println("Removed the demo link and subject.");
            System.out.println("Deleted (history removed): " + tutors.delete(demo.id()));
            System.out.println("Found after delete:        " + tutors.findById(demo.id()).isPresent());
        } finally {
            Long leftSubject = subjectId;
            if (leftSubject != null) {
                removeIfLeft(() -> true, () -> history.removeDemoSubject(demo.id(), leftSubject));
            }
            removeIfLeft(() -> tutors.findById(demo.id()).isPresent(), () -> tutors.delete(demo.id()));
        }
    }

    static void showMonthlyReport(MonthlyTutorSummaryDao report, YearMonth month) {
        heading("Monthly tutor summary, " + month);
        List<MonthlyTutorSummary> rows = report.findByMonth(month);
        if (rows.isEmpty()) {
            System.out.println("No sessions in " + month + ".");
            return;
        }
        System.out.printf("%-12s %9s %7s %9s %9s %9s %10s %12s%n",
                "Tutor", "Delivered", "Hours", "Attended", "No-shows", "Cancelled", "Unrecorded", "Revenue GHS");
        for (MonthlyTutorSummary row : rows) {
            System.out.printf("%-12s %9d %7.2f %9d %9d %9d %10d %12.2f%n",
                    row.tutor(), row.sessionsDelivered(), row.hoursDelivered(), row.studentsAttended(),
                    row.studentNoShows(), row.sessionsCancelled(), row.sessionsStillScheduled(), row.revenueGhs());
        }
    }

    /** Deletes a demo record that a failed step left behind, without hiding the original failure. */
    static void removeIfLeft(BooleanSupplier stillThere, Runnable delete) {
        try {
            if (stillThere.getAsBoolean()) {
                delete.run();
            }
        } catch (DataAccessException e) {
            System.err.println("Could not remove a demo record: " + e.getMessage());
        }
    }

    private static void heading(String title) {
        System.out.println();
        System.out.println("== " + title + " ==");
    }

    /**
     * Gives the demo tutor a history outside the two DAOs: a demo subject and an UNVERIFIED
     * tutor-subject link. Every statement is parameterised, and each change runs in its own
     * transaction under the configured staff user, because {@code tutor_subject} is audited.
     */
    static class DemoHistory {

        private static final String SET_STAFF_USER = "SELECT set_config('brightpath.staff_user_id', ?, true)";
        private static final String INSERT_SUBJECT =
                "INSERT INTO brightpath.subject (subject_name) VALUES (?) RETURNING subject_id";
        private static final String INSERT_LINK =
                "INSERT INTO brightpath.tutor_subject (tutor_id, subject_id, qualification_status) VALUES (?, ?, 'UNVERIFIED')";
        private static final String DELETE_LINK =
                "DELETE FROM brightpath.tutor_subject WHERE tutor_id = ? AND subject_id = ?";
        private static final String DELETE_SUBJECT = "DELETE FROM brightpath.subject WHERE subject_id = ?";

        private final ConnectionProvider connections;
        private final long staffUserId;

        DemoHistory(ConnectionProvider connections, long staffUserId) {
            this.connections = connections;
            this.staffUserId = staffUserId;
        }

        long linkToDemoSubject(long tutorId, String subjectName) {
            try (Connection connection = connections.getConnection()) {
                connection.setAutoCommit(false);
                try {
                    setStaffUser(connection);
                    long subjectId;
                    try (PreparedStatement insert = connection.prepareStatement(INSERT_SUBJECT)) {
                        insert.setString(1, subjectName);
                        try (ResultSet keys = insert.executeQuery()) {
                            if (!keys.next()) {
                                throw new SQLException("The database returned no generated subject_id");
                            }
                            subjectId = keys.getLong("subject_id");
                        }
                    }
                    try (PreparedStatement link = connection.prepareStatement(INSERT_LINK)) {
                        link.setLong(1, tutorId);
                        link.setLong(2, subjectId);
                        link.executeUpdate();
                    }
                    connection.commit();
                    return subjectId;
                } catch (SQLException | RuntimeException e) {
                    rollBack(connection, e);
                    throw e;
                }
            } catch (SQLException e) {
                throw new DataAccessException("Failed to give demo tutor " + tutorId + " a history", e);
            }
        }

        void removeDemoSubject(long tutorId, long subjectId) {
            try (Connection connection = connections.getConnection()) {
                connection.setAutoCommit(false);
                try {
                    setStaffUser(connection);
                    try (PreparedStatement unlink = connection.prepareStatement(DELETE_LINK)) {
                        unlink.setLong(1, tutorId);
                        unlink.setLong(2, subjectId);
                        unlink.executeUpdate();
                    }
                    try (PreparedStatement delete = connection.prepareStatement(DELETE_SUBJECT)) {
                        delete.setLong(1, subjectId);
                        delete.executeUpdate();
                    }
                    connection.commit();
                } catch (SQLException | RuntimeException e) {
                    rollBack(connection, e);
                    throw e;
                }
            } catch (SQLException e) {
                throw new DataAccessException("Failed to remove demo subject " + subjectId, e);
            }
        }

        /** Rolls back after a failure; a failed rollback is attached to the original error, never hides it. */
        private static void rollBack(Connection connection, Exception failure) {
            try {
                connection.rollback();
            } catch (SQLException rollbackFailure) {
                failure.addSuppressed(rollbackFailure);
            }
        }

        private void setStaffUser(Connection connection) throws SQLException {
            try (PreparedStatement statement = connection.prepareStatement(SET_STAFF_USER)) {
                statement.setString(1, Long.toString(staffUserId));
                statement.execute();
            }
        }
    }
}
