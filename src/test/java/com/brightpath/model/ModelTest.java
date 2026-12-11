package com.brightpath.model;

import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.Arguments;
import org.junit.jupiter.params.provider.MethodSource;

import java.util.stream.Stream;

import static org.junit.jupiter.api.Assertions.assertAll;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNotEquals;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** The models' constructors and value equality, which the DAO tests rely on to compare records. */
class ModelTest {

    @Test
    void newStudentHasNoIdAndIsActive() {
        Student student = new Student("Esi Quaye");

        assertAll(
                () -> assertNull(student.getId()),
                () -> assertEquals("Esi Quaye", student.getFullName()),
                () -> assertTrue(student.isActive()));
    }

    @Test
    void newTutorHasNoIdNoStaffUserAndIsActive() {
        Tutor tutor = new Tutor("Ms Bonsu");

        assertAll(
                () -> assertNull(tutor.getId()),
                () -> assertEquals("Ms Bonsu", tutor.getFullName()),
                () -> assertNull(tutor.getStaffUserId()),
                () -> assertTrue(tutor.isActive()));
    }

    @Test
    void studentsWithTheSameValuesAreEqual() {
        Student first = new Student(1L, "Esi Quaye", true);
        Student second = new Student(1L, "Esi Quaye", true);

        assertEquals(first, second);
        assertEquals(first.hashCode(), second.hashCode());
    }

    @Test
    void tutorsWithTheSameValuesAreEqual() {
        Tutor first = new Tutor(1L, "Ms Bonsu", 5L, true);
        Tutor second = new Tutor(1L, "Ms Bonsu", 5L, true);

        assertEquals(first, second);
        assertEquals(first.hashCode(), second.hashCode());
    }

    static Stream<Arguments> differentStudents() {
        Student base = new Student(1L, "Esi Quaye", true);
        return Stream.of(
                Arguments.of(base, new Student(2L, "Esi Quaye", true)),
                Arguments.of(base, new Student(1L, "Esi Quaye-Mensah", true)),
                Arguments.of(base, new Student(1L, "Esi Quaye", false)));
    }

    @ParameterizedTest
    @MethodSource("differentStudents")
    void studentsDifferingInAnyFieldAreNotEqual(Student base, Student other) {
        assertNotEquals(base, other);
    }

    static Stream<Arguments> differentTutors() {
        Tutor base = new Tutor(1L, "Ms Bonsu", 5L, true);
        return Stream.of(
                Arguments.of(base, new Tutor(2L, "Ms Bonsu", 5L, true)),
                Arguments.of(base, new Tutor(1L, "Ms Bonsu-Addo", 5L, true)),
                Arguments.of(base, new Tutor(1L, "Ms Bonsu", null, true)),
                Arguments.of(base, new Tutor(1L, "Ms Bonsu", 5L, false)));
    }

    @ParameterizedTest
    @MethodSource("differentTutors")
    void tutorsDifferingInAnyFieldAreNotEqual(Tutor base, Tutor other) {
        assertNotEquals(base, other);
    }
}
