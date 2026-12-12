package com.brightpath.dao.impl;

import com.brightpath.model.MonthlyTutorSummary;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

import java.math.BigDecimal;
import java.sql.SQLException;
import java.time.LocalDate;
import java.time.YearMonth;
import java.util.List;
import java.util.UUID;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** MonthlyTutorSummaryDaoImpl against the PostgreSQL test database; each test is rolled back. */
class MonthlyTutorSummaryDaoIT extends DatabaseTestSupport {

    /** A month no other test data uses. */
    static final YearMonth MONTH = YearMonth.of(2032, 3);

    MonthlyTutorSummaryDaoImpl report;
    long tutor;

    @BeforeEach
    void createFixture() throws SQLException {
        report = new MonthlyTutorSummaryDaoImpl(database);
        tutor = insertReturningId("""
                INSERT INTO brightpath.tutor (full_name)
                VALUES ('Report Tutor')
                RETURNING tutor_id""");
        long subject = insertReturningId("""
                INSERT INTO brightpath.subject (subject_name)
                VALUES (?)
                RETURNING subject_id""", "Test subject " + UUID.randomUUID());
        execute("""
                INSERT INTO brightpath.tutor_subject (tutor_id, subject_id, qualification_status, confirmed_by, confirmed_at)
                VALUES (?, ?, 'CONFIRMED', ?, now())""", tutor, subject, staffUserId);
        long student = insertReturningId("""
                INSERT INTO brightpath.student (full_name)
                VALUES ('Report Student')
                RETURNING student_id""");
        long booked = insertSession(subject, "2032-03-08 10:00");
        execute("INSERT INTO brightpath.session_participant (tutoring_session_id, student_id) VALUES (?, ?)",
                booked, student);
        long cancelled = insertSession(subject, "2032-03-09 10:00");
        execute("""
                UPDATE brightpath.tutoring_session
                SET status = 'CANCELLED', cancelled_by = ?, cancelled_at = now(), cancellation_party = 'CENTRE'
                WHERE tutoring_session_id = ?""", staffUserId, cancelled);
    }

    long insertSession(long subject, String accraTime) throws SQLException {
        return insertReturningId("""
                INSERT INTO brightpath.tutoring_session (tutor_id, subject_id, scheduled_start, duration_minutes)
                VALUES (?, ?, (?::timestamp AT TIME ZONE 'Africa/Accra'), 60)
                RETURNING tutoring_session_id""", tutor, subject, accraTime);
    }

    @Test
    void reportsTheTutorsSessionsForTheMonth() {
        MonthlyTutorSummary row = report.findByMonth(MONTH).stream()
                .filter(r -> r.tutorId() == tutor)
                .findFirst()
                .orElseThrow();

        assertEquals(LocalDate.of(2032, 3, 1), row.month());
        assertEquals("Report Tutor", row.tutor());
        assertEquals(0, row.sessionsDelivered());
        assertEquals(0, row.studentsAttended());
        assertEquals(0, row.studentNoShows());
        assertEquals(1, row.sessionsCancelled(), "the cancelled session");
        assertEquals(1, row.sessionsStillScheduled(), "the booked session has no outcome yet");
        // Amounts are compared by value: the view returns 0 or 0.00 depending on the row.
        assertEquals(0, row.hoursDelivered().compareTo(BigDecimal.ZERO));
        assertEquals(0, row.revenueGhs().compareTo(BigDecimal.ZERO));
    }

    @Test
    void listsEveryTutorOnceForAMonthWithSessions() throws SQLException {
        List<MonthlyTutorSummary> summary = report.findByMonth(MONTH);

        assertEquals(countTutors(), summary.size());
        assertEquals(summary.size(), summary.stream().map(MonthlyTutorSummary::tutorId).distinct().count());
    }

    @Test
    void returnsNothingForAMonthWithoutSessions() {
        assertTrue(report.findByMonth(YearMonth.of(1999, 1)).isEmpty());
    }
}
