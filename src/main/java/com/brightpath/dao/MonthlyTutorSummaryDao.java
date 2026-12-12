package com.brightpath.dao;

import com.brightpath.model.MonthlyTutorSummary;

import java.time.YearMonth;
import java.util.List;

/** Read-only access to the monthly management report, view brightpath.monthly_tutor_summary. */
public interface MonthlyTutorSummaryDao {

    /**
     * Every tutor's row for one month, highest revenue first. Empty if no session falls in the month.
     *
     * @throws IllegalArgumentException if {@code month} is null
     */
    List<MonthlyTutorSummary> findByMonth(YearMonth month);
}
