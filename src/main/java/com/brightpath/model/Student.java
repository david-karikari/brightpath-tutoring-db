
package com.brightpath.model;

/**
 * A student of the centre (table brightpath.student).
 */
public record Student(
        Long id,
        String fullName,
        boolean active
) {

    public Student(String fullName) {
        this(null, fullName, true);
    }
}
