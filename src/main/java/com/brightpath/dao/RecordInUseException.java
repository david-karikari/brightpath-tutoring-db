package com.brightpath.dao;

/**
 * The database refused a delete because other records still refer to the row,
 * for example a student with sessions or rates. Deactivate the record instead.
 */
public class RecordInUseException extends DataAccessException {

    public RecordInUseException(String message, Throwable cause) {
        super(message, cause);
    }
}
