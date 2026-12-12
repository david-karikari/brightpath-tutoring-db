package com.brightpath.dao.impl;

import com.brightpath.config.ConnectionProvider;
import com.brightpath.dao.MonthlyTutorSummaryDao;
import com.brightpath.model.MonthlyTutorSummary;

import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.time.LocalDate;
import java.time.YearMonth;
import java.util.ArrayList;
import java.util.List;

/** JDBC implementation of {@link MonthlyTutorSummaryDao} over view brightpath.monthly_tutor_summary. */
public class MonthlyTutorSummaryDaoImpl implements MonthlyTutorSummaryDao {

    private static final String SELECT_BY_MONTH = """
            SELECT month, tutor_id, tutor, sessions_delivered, hours_delivered, students_attended,
                   student_no_shows, sessions_cancelled, sessions_still_scheduled, revenue_ghs
            FROM brightpath.monthly_tutor_summary
            WHERE month = ?
            ORDER BY revenue_ghs DESC, tutor, tutor_id""";

    /** No staff user: this DAO only reads, and reads need no audit actor. */
    private static final long NO_STAFF_USER = 0;

    private final JdbcSupport jdbc;

    public MonthlyTutorSummaryDaoImpl(ConnectionProvider connections) {
        this.jdbc = new JdbcSupport(connections, NO_STAFF_USER);
    }

    @Override
    public List<MonthlyTutorSummary> findByMonth(YearMonth month) {
        if (month == null) {
            throw new IllegalArgumentException("A month is required");
        }
        return jdbc.read("read the monthly tutor summary for " + month, connection -> {
            try (PreparedStatement statement = connection.prepareStatement(SELECT_BY_MONTH)) {
                statement.setObject(1, month.atDay(1));
                try (ResultSet rows = statement.executeQuery()) {
                    List<MonthlyTutorSummary> summary = new ArrayList<>();
                    while (rows.next()) {
                        summary.add(map(rows));
                    }
                    return summary;
                }
            }
        });
    }

    private static MonthlyTutorSummary map(ResultSet row) throws SQLException {
        return new MonthlyTutorSummary(
                row.getObject("month", LocalDate.class),
                row.getLong("tutor_id"),
                row.getString("tutor"),
                row.getLong("sessions_delivered"),
                row.getBigDecimal("hours_delivered"),
                row.getLong("students_attended"),
                row.getLong("student_no_shows"),
                row.getLong("sessions_cancelled"),
                row.getLong("sessions_still_scheduled"),
                row.getBigDecimal("revenue_ghs"));
    }
}
