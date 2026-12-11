package com.brightpath.model;

import java.math.BigDecimal;
import java.time.LocalDate;

/**
 * One row of the view brightpath.monthly_tutor_summary: what one tutor delivered in one month.
 * Read-only; the view computes it from sessions, participations and the billed rates.
 *
 * @param month                  the first day of the month (Africa/Accra time)
 * @param tutorId                the tutor
 * @param tutor                  the tutor's name
 * @param sessionsDelivered      HELD sessions with at least one attended student (the Q1 rule)
 * @param hoursDelivered         the length of those sessions, in hours
 * @param studentsAttended       attended participations
 * @param studentNoShows         no-show participations
 * @param sessionsCancelled      cancelled sessions
 * @param sessionsStillScheduled sessions whose outcome is not yet recorded
 * @param revenueGhs             attended participations at their billed rate (the Q2 rule)
 */
public record MonthlyTutorSummary(
        LocalDate month,
        long tutorId,
        String tutor,
        long sessionsDelivered,
        BigDecimal hoursDelivered,
        long studentsAttended,
        long studentNoShows,
        long sessionsCancelled,
        long sessionsStillScheduled,
        BigDecimal revenueGhs) {
}
