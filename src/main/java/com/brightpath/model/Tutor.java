package com.brightpath.model;

import java.util.Objects;

/**
 * A tutor (table brightpath.tutor). A tutor may be linked to the staff user they log in as;
 * the link is optional and at most one tutor can use each staff user.
 */
public class Tutor {

    private Long id;
    private String fullName;
    private Long staffUserId;
    private boolean active;

    public Tutor(String fullName) {
        this(null, fullName, null, true);
    }

    public Tutor(Long id, String fullName, Long staffUserId, boolean active) {
        this.id = id;
        this.fullName = fullName;
        this.staffUserId = staffUserId;
        this.active = active;
    }

    public Long getId() {
        return id;
    }

    public void setId(Long id) {
        this.id = id;
    }

    public String getFullName() {
        return fullName;
    }

    public void setFullName(String fullName) {
        this.fullName = fullName;
    }

    public Long getStaffUserId() {
        return staffUserId;
    }

    public void setStaffUserId(Long staffUserId) {
        this.staffUserId = staffUserId;
    }

    public boolean isActive() {
        return active;
    }

    public void setActive(boolean active) {
        this.active = active;
    }

    @Override
    public boolean equals(Object other) {
        if (this == other) {
            return true;
        }
        if (!(other instanceof Tutor tutor)) {
            return false;
        }
        return active == tutor.active
                && Objects.equals(id, tutor.id)
                && Objects.equals(fullName, tutor.fullName)
                && Objects.equals(staffUserId, tutor.staffUserId);
    }

    @Override
    public int hashCode() {
        return Objects.hash(id, fullName, staffUserId, active);
    }

    @Override
    public String toString() {
        return "Tutor[id=" + id + ", fullName=" + fullName + ", staffUserId=" + staffUserId
                + ", active=" + active + "]";
    }
}
