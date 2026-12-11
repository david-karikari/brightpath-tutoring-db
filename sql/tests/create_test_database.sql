-- Bright Path Tutoring Centre - test database for the Java integration tests
-- Run from the project folder: psql -h localhost -U postgres -d postgres -f sql/tests/create_test_database.sql

DROP DATABASE IF EXISTS brightpath_tutoring_test;
CREATE DATABASE brightpath_tutoring_test;

\c brightpath_tutoring_test
\i sql/schema.sql
