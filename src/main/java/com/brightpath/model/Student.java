package com.brightpath.model;

import java.util.Objects;

/** A student of the centre (table brightpath.student). */
public class Student {

    private Long id;
    private String fullName;
    private boolean active;

    public Student(String fullName) {
        this(null, fullName, true);
    }

    public Student(Long id, String fullName, boolean active) {
        this.id = id;
        this.fullName = fullName;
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
        if (!(other instanceof Student student)) {
            return false;
        }
        return active == student.active
                && Objects.equals(id, student.id)
                && Objects.equals(fullName, student.fullName);
    }

    @Override
    public int hashCode() {
        return Objects.hash(id, fullName, active);
    }

    @Override
    public String toString() {
        return "Student[id=" + id + ", fullName=" + fullName + ", active=" + active + "]";
    }
}
