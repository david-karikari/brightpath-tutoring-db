package com.brightpath.dao;

/**
 * The database refused a change because it breaks one of the schema's data rules: a unique,
 * check, foreign key or exclusion constraint (SQLSTATE class 23). The message
 * carries the server's explanation. The change was rolled back; correct the data and try again.
 */
public class DataRuleViolationException extends DataAccessException {

    private final String constraintName;

    public DataRuleViolationException(String message, String constraintName, Throwable cause) {
        super(message, cause);
        this.constraintName = constraintName;
    }

    /** The constraint the server named, or {@code null} when none was reported. */
    public String getConstraintName() {
        return constraintName;
    }
}
