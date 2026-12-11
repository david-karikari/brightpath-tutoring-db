package com.brightpath.app;

import com.brightpath.config.DatabaseConfig;
import com.brightpath.config.DatabaseConnection;
import com.brightpath.dao.DataAccessException;
import com.brightpath.dao.RecordInUseException;
import com.brightpath.dao.StudentDao;
import com.brightpath.dao.TutorDao;
import com.brightpath.dao.impl.StudentDaoImpl;
import com.brightpath.dao.impl.TutorDaoImpl;
import com.brightpath.model.Student;
import com.brightpath.model.Tutor;

import java.sql.Connection;
import java.sql.DatabaseMetaData;
import java.sql.SQLException;

/**
 * Walks through create, read, update, deactivate and delete for students and tutors.
 *
 * <p>It only changes the records it creates itself, and deletes them at the end.
 * The seeded records are only read, apart from one delete attempt that the database refuses.
 * Each run still leaves four permanent {@code audit_log} entries for the student it creates
 * (insert, update, deactivate and delete), because the audit log can never be changed.
 */
public final class Main {

    private static final long SEEDED_STUDENT_ID = 1;
    private static final long SEEDED_TUTOR_ID = 1;

    private Main() {
    }

    public static void main(String[] args) {
        DatabaseConfig config = DatabaseConfig.load(DatabaseConfig.DEFAULT_FILE);
        DatabaseConnection database = new DatabaseConnection(config);

        try {
            printConnection(database);
            showStudentCrud(new StudentDaoImpl(database, config.staffUserId()));
            showTutorCrud(new TutorDaoImpl(database, config.staffUserId()));
            System.out.println();
            System.out.println("Finished.");
        } catch (DataAccessException e) {
            System.err.println("Failed: " + e.getMessage());
            if (e.getCause() != null) {
                System.err.println("Cause: " + e.getCause().getMessage());
            }
            System.exit(1);
        }
    }

    private static void printConnection(DatabaseConnection database) {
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

    private static void showStudentCrud(StudentDao students) {
        heading("Students");
        Student newStudent = students.create(new Student("Ama Boateng"));
        try {
            System.out.println("Created:         " + newStudent);
            System.out.println("Found by id:     " + students.findById(newStudent.getId()).orElseThrow());

            newStudent.setFullName("Ama Boateng-Asare");
            System.out.println("Updated:         " + students.update(newStudent));
            System.out.println("After update:    " + students.findById(newStudent.getId()).orElseThrow());

            System.out.println("All students:");
            students.findAll().forEach(student -> System.out.println("  " + student));

            System.out.println("Deactivated:     " + students.deactivate(newStudent.getId()));
            System.out.println("After deactivate:" + students.findById(newStudent.getId()).orElseThrow());

            System.out.println("Deleted (no history): " + students.delete(newStudent.getId()));
            System.out.println("Found after delete: " + students.findById(newStudent.getId()).isPresent());
        } finally {
            removeIfLeft(() -> students.findById(newStudent.getId()).isPresent(), () -> students.delete(newStudent.getId()));
        }

        Student seeded = students.findById(SEEDED_STUDENT_ID).orElseThrow();
        System.out.println("Trying to delete " + seeded.getFullName() + ", who has sessions and rates:");
        try {
            students.delete(SEEDED_STUDENT_ID);
            System.out.println("  Unexpected: the delete succeeded");
        } catch (RecordInUseException e) {
            System.out.println("  Refused: " + e.getMessage());
        }
        System.out.println("  Still there:   " + students.findById(SEEDED_STUDENT_ID).orElseThrow());
    }

    private static void showTutorCrud(TutorDao tutors) {
        heading("Tutors");
        Tutor newTutor = tutors.create(new Tutor("Kwesi Asante"));
        try {
            System.out.println("Created:         " + newTutor);
            System.out.println("Found by id:     " + tutors.findById(newTutor.getId()).orElseThrow());

            newTutor.setFullName("Kwesi Asante-Owusu");
            System.out.println("Updated:         " + tutors.update(newTutor));
            System.out.println("After update:    " + tutors.findById(newTutor.getId()).orElseThrow());

            System.out.println("All tutors:");
            tutors.findAll().forEach(tutor -> System.out.println("  " + tutor));

            System.out.println("Deactivated:     " + tutors.deactivate(newTutor.getId()));
            System.out.println("After deactivate:" + tutors.findById(newTutor.getId()).orElseThrow());

            System.out.println("Deleted (no history): " + tutors.delete(newTutor.getId()));
            System.out.println("Found after delete: " + tutors.findById(newTutor.getId()).isPresent());
        } finally {
            removeIfLeft(() -> tutors.findById(newTutor.getId()).isPresent(), () -> tutors.delete(newTutor.getId()));
        }

        Tutor seeded = tutors.findById(SEEDED_TUTOR_ID).orElseThrow();
        System.out.println("Trying to delete " + seeded.getFullName() + ", who has sessions and subjects:");
        try {
            tutors.delete(SEEDED_TUTOR_ID);
            System.out.println("  Unexpected: the delete succeeded");
        } catch (RecordInUseException e) {
            System.out.println("  Refused: " + e.getMessage());
        }
        System.out.println("  Still there:   " + tutors.findById(SEEDED_TUTOR_ID).orElseThrow());
    }

    /** Deletes a new record that a failed step left behind, without hiding the original failure. */
    private static void removeIfLeft(java.util.function.BooleanSupplier stillThere, Runnable delete) {
        try {
            if (stillThere.getAsBoolean()) {
                delete.run();
            }
        } catch (DataAccessException e) {
            System.err.println("Could not remove the new record: " + e.getMessage());
        }
    }

    private static void heading(String title) {
        System.out.println();
        System.out.println("== " + title + " ==");
    }
}
