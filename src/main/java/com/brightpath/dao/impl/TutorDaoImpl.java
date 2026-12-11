package com.brightpath.dao.impl;

import com.brightpath.config.ConnectionProvider;
import com.brightpath.dao.DataAccessException;
import com.brightpath.dao.RecordInUseException;
import com.brightpath.dao.TutorDao;
import com.brightpath.model.Tutor;

import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.sql.Types;
import java.util.ArrayList;
import java.util.List;
import java.util.Optional;

/** JDBC implementation of {@link TutorDao} over table brightpath.tutor. */
public class TutorDaoImpl implements TutorDao {

    private static final String INSERT = """
            INSERT INTO brightpath.tutor (full_name, staff_user_id, is_active)
            VALUES (?, ?, ?)
            RETURNING tutor_id""";

    private static final String SELECT_BY_ID = """
            SELECT tutor_id, full_name, staff_user_id, is_active
            FROM brightpath.tutor
            WHERE tutor_id = ?""";

    private static final String SELECT_ALL = """
            SELECT tutor_id, full_name, staff_user_id, is_active
            FROM brightpath.tutor
            ORDER BY tutor_id""";

    private static final String UPDATE = """
            UPDATE brightpath.tutor
            SET full_name = ?, staff_user_id = ?, is_active = ?
            WHERE tutor_id = ?""";

    private static final String DELETE = """
            DELETE FROM brightpath.tutor
            WHERE tutor_id = ?""";

    private static final String DEACTIVATE = """
            UPDATE brightpath.tutor
            SET is_active = false
            WHERE tutor_id = ?""";

    private final JdbcSupport jdbc;

    public TutorDaoImpl(ConnectionProvider connections, long staffUserId) {
        this.jdbc = new JdbcSupport(connections, staffUserId);
    }

    @Override
    public Tutor create(Tutor tutor) {
        requireName(tutor);
        try {
            long id = jdbc.write(connection -> {
                try (PreparedStatement statement = connection.prepareStatement(INSERT)) {
                    statement.setString(1, tutor.getFullName());
                    setNullableLong(statement, 2, tutor.getStaffUserId());
                    statement.setBoolean(3, tutor.isActive());
                    try (ResultSet keys = statement.executeQuery()) {
                        if (!keys.next()) {
                            throw new SQLException("The database returned no generated tutor_id");
                        }
                        return keys.getLong("tutor_id");
                    }
                }
            });
            tutor.setId(id);
            return tutor;
        } catch (SQLException e) {
            throw new DataAccessException("Failed to create tutor " + tutor.getFullName(), e);
        }
    }

    @Override
    public Optional<Tutor> findById(long id) {
        return jdbc.read("find tutor " + id, connection -> {
            try (PreparedStatement statement = connection.prepareStatement(SELECT_BY_ID)) {
                statement.setLong(1, id);
                try (ResultSet rows = statement.executeQuery()) {
                    return rows.next() ? Optional.of(map(rows)) : Optional.empty();
                }
            }
        });
    }

    @Override
    public List<Tutor> findAll() {
        return jdbc.read("list tutors", connection -> {
            try (PreparedStatement statement = connection.prepareStatement(SELECT_ALL);
                 ResultSet rows = statement.executeQuery()) {
                List<Tutor> tutors = new ArrayList<>();
                while (rows.next()) {
                    tutors.add(map(rows));
                }
                return tutors;
            }
        });
    }

    @Override
    public boolean update(Tutor tutor) {
        if (tutor.getId() == null) {
            throw new IllegalArgumentException("Cannot update a tutor that has no id");
        }
        requireName(tutor);
        try {
            return jdbc.write(connection -> {
                try (PreparedStatement statement = connection.prepareStatement(UPDATE)) {
                    statement.setString(1, tutor.getFullName());
                    setNullableLong(statement, 2, tutor.getStaffUserId());
                    statement.setBoolean(3, tutor.isActive());
                    statement.setLong(4, tutor.getId());
                    return statement.executeUpdate() == 1;
                }
            });
        } catch (SQLException e) {
            throw new DataAccessException("Failed to update tutor " + tutor.getId(), e);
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
                throw new RecordInUseException("Tutor " + id + " has sessions or subjects on record "
                        + "and cannot be deleted; deactivate the tutor instead", e);
            }
            throw new DataAccessException("Failed to delete tutor " + id, e);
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
            throw new DataAccessException("Failed to deactivate tutor " + id, e);
        }
    }

    private static Tutor map(ResultSet row) throws SQLException {
        long staffUserId = row.getLong("staff_user_id");
        Long staffUser = row.wasNull() ? null : staffUserId;
        return new Tutor(row.getLong("tutor_id"), row.getString("full_name"), staffUser, row.getBoolean("is_active"));
    }

    private static void setNullableLong(PreparedStatement statement, int index, Long value) throws SQLException {
        if (value == null) {
            statement.setNull(index, Types.BIGINT);
        } else {
            statement.setLong(index, value);
        }
    }

    private static void requireName(Tutor tutor) {
        if (tutor.getFullName() == null || tutor.getFullName().isBlank()) {
            throw new IllegalArgumentException("A tutor needs a full name");
        }
    }
}
