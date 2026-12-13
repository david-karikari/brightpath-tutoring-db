
package com.brightpath.model;

/**
 * A tutor (table brightpath.tutor). A tutor may be linked to the staff user they log in as;
 * the link is optional and at most one tutor can use each staff user.
 */
public record Tutor(
        Long id,
        String fullName,
        Long staffUserId,
        boolean active
) {

    public Tutor(String fullName) {
        this(null, fullName, null, true);
    }
}
