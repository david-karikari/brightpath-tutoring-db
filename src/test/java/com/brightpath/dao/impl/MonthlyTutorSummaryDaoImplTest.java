package com.brightpath.dao.impl;

import com.brightpath.config.ConnectionProvider;
import com.brightpath.dao.DataAccessException;
import com.brightpath.model.MonthlyTutorSummary;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;

import java.math.BigDecimal;
import java.sql.Connection;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.time.LocalDate;
import java.time.YearMonth;
import java.util.List;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertSame;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.verifyNoInteractions;
import static org.mockito.Mockito.when;

/** Input checks, parameter binding, row mapping and error translation, without a database. */
@ExtendWith(MockitoExtension.class)
class MonthlyTutorSummaryDaoImplTest {

    @Mock
    ConnectionProvider connections;
    @Mock
    Connection connection;
    @Mock
    PreparedStatement statement;
    @Mock
    ResultSet rows;

    @Test
    void rejectsAMissingMonthWithoutTouchingTheDatabase() {
        MonthlyTutorSummaryDaoImpl report = new MonthlyTutorSummaryDaoImpl(connections);

        assertThrows(IllegalArgumentException.class, () -> report.findByMonth(null));

        verifyNoInteractions(connections);
    }

    @Test
    void bindsTheFirstDayOfTheMonthAndMapsEachRow() throws SQLException {
        when(connections.getConnection()).thenReturn(connection);
        when(connection.prepareStatement(anyString())).thenReturn(statement);
        when(statement.executeQuery()).thenReturn(rows);
        when(rows.next()).thenReturn(true, false);
        when(rows.getObject("month", LocalDate.class)).thenReturn(LocalDate.of(2025, 2, 1));
        when(rows.getLong("tutor_id")).thenReturn(1L);
        when(rows.getString("tutor")).thenReturn("Mr Adjei");
        when(rows.getLong("sessions_delivered")).thenReturn(13L);
        when(rows.getBigDecimal("hours_delivered")).thenReturn(new BigDecimal("13.00"));
        when(rows.getLong("students_attended")).thenReturn(13L);
        when(rows.getLong("student_no_shows")).thenReturn(1L);
        when(rows.getLong("sessions_cancelled")).thenReturn(1L);
        when(rows.getLong("sessions_still_scheduled")).thenReturn(0L);
        when(rows.getBigDecimal("revenue_ghs")).thenReturn(new BigDecimal("880.00"));

        List<MonthlyTutorSummary> summary = new MonthlyTutorSummaryDaoImpl(connections).findByMonth(YearMonth.of(2025, 2));

        verify(statement).setObject(1, LocalDate.of(2025, 2, 1));
        assertEquals(List.of(new MonthlyTutorSummary(LocalDate.of(2025, 2, 1), 1, "Mr Adjei", 13,
                new BigDecimal("13.00"), 13, 1, 1, 0, new BigDecimal("880.00"))), summary);
        verify(connection).close();
    }

    @Test
    void connectionFailureIsReportedAsDataAccessException() throws SQLException {
        SQLException refused = new SQLException("connection refused", "08001");
        when(connections.getConnection()).thenThrow(refused);

        DataAccessException thrown = assertThrows(DataAccessException.class,
                () -> new MonthlyTutorSummaryDaoImpl(connections).findByMonth(YearMonth.of(2025, 2)));

        assertSame(refused, thrown.getCause());
    }
}
