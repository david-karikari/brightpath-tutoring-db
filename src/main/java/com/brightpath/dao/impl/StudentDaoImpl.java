package com.brightpath.dao.impl;

import com.brightpath.config.ConnectionProvider;
import com.brightpath.dao.DataAccessException;
import com.brightpath.dao.RecordInUseException;
import com.brightpath.dao.StudentDao;
import com.brightpath.model.Student;

import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.util.ArrayList;
import java.util.List;
import java.util.Optional;

/** JDBC implementation of {@link StudentDao} over table brightpath.student. */
public class StudentDaoImpl implements StudentDao {

    private static final String INSERT = """
            INSERT INTO brightpath.student (full_name, is_active)
            VALUES (?, ?)
            RETURNING student_id""";

    private static final String SELECT_BY_ID = """
            SELECT student_id, full_name, is_active
            FROM brightpath.student
            WHERE student_id = ?""";

    private static final String SELECT_ALL = """
            SELECT student_id, full_name, is_active
            FROM brightpath.student
            ORDER BY student_id""";

    private static final String UPDATE = """
            UPDATE brightpath.student
            SET full_name = ?, is_active = ?
            WHERE student_id = ?""";

    private static final String DELETE = """
            DELETE FROM brightpath.student
            WHERE student_id = ?""";

    private static final String DEACTIVATE = """
            UPDATE brightpath.student
            SET is_active = false
            WHERE student_id = ?""";

    private final JdbcSupport jdbc;

    public StudentDaoImpl(ConnectionProvider connections, long staffUserId) {
        this.jdbc = new JdbcSupport(connections, staffUserId);
    }

    @Override
    public Student create(Student student) {
        requireName(student);
        try {
            long id = jdbc.write(connection -> {
                try (PreparedStatement statement = connection.prepareStatement(INSERT)) {
                    statement.setString(1, student.getFullName());
                    statement.setBoolean(2, student.isActive());
                    try (ResultSet keys = statement.executeQuery()) {
                        if (!keys.next()) {
                            throw new SQLException("The database returned no generated student_id");
                        }
                        return keys.getLong("student_id");
                    }
                }
            });
            student.setId(id);
            return student;
        } catch (SQLException e) {
            throw new DataAccessException("Failed to create student " + student.getFullName(), e);
        }
    }

    @Override
    public Optional<Student> findById(long id) {
        return jdbc.read("find student " + id, connection -> {
            try (PreparedStatement statement = connection.prepareStatement(SELECT_BY_ID)) {
                statement.setLong(1, id);
                try (ResultSet rows = statement.executeQuery()) {
                    return rows.next() ? Optional.of(map(rows)) : Optional.empty();
                }
            }
        });
    }

    @Override
    public List<Student> findAll() {
        return jdbc.read("list students", connection -> {
            try (PreparedStatement statement = connection.prepareStatement(SELECT_ALL);
                 ResultSet rows = statement.executeQuery()) {
                List<Student> students = new ArrayList<>();
                while (rows.next()) {
                    students.add(map(rows));
                }
                return students;
            }
        });
    }

    @Override
    public boolean update(Student student) {
        if (student.getId() == null) {
            throw new IllegalArgumentException("Cannot update a student that has no id");
        }
        requireName(student);
        try {
            return jdbc.write(connection -> {
                try (PreparedStatement statement = connection.prepareStatement(UPDATE)) {
                    statement.setString(1, student.getFullName());
                    statement.setBoolean(2, student.isActive());
                    statement.setLong(3, student.getId());
                    return statement.executeUpdate() == 1;
                }
            });
        } catch (SQLException e) {
            throw new DataAccessException("Failed to update student " + student.getId(), e);
        }
    }

    @Override
    public boolean delete(long id) {
        try {
            return jdbc.write(connection -> {
                try (PreparedStatement statement = connection.prepareStatement(DELETE)) {
                    statement.setLong(1, id);
                    return statement.executeUpdate() == 1;
                }
            });
        } catch (SQLException e) {
            if (JdbcSupport.isStillReferenced(e)) {
                throw new RecordInUseException("Student " + id + " has rates, sessions or other history "
                        + "and cannot be deleted; deactivate the student instead", e);
            }
            throw new DataAccessException("Failed to delete student " + id, e);
        }
    }

    @Override
    public boolean deactivate(long id) {
        try {
            return jdbc.write(connection -> {
                try (PreparedStatement statement = connection.prepareStatement(DEACTIVATE)) {
                    statement.setLong(1, id);
                    return statement.executeUpdate() == 1;
                }
            });
        } catch (SQLException e) {
            throw new DataAccessException("Failed to deactivate student " + id, e);
        }
    }

    private static Student map(ResultSet row) throws SQLException {
        return new Student(row.getLong("student_id"), row.getString("full_name"), row.getBoolean("is_active"));
    }

    private static void requireName(Student student) {
        if (student.getFullName() == null || student.getFullName().isBlank()) {
            throw new IllegalArgumentException("A student needs a full name");
        }
    }
}
