package com.brightpath.config;

import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;

import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Map;

import static org.junit.jupiter.api.Assertions.assertAll;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

class DatabaseConfigTest {

    private static final String COMPLETE_FILE = """
            db.url=jdbc:postgresql://localhost:5432/from_file
            db.user=file_user
            db.password=file_password
            app.staff-user-id=2
            """;

    @TempDir
    Path folder;

    @Test
    void readsEverySettingFromTheFile() throws IOException {
        Path file = write(COMPLETE_FILE);

        DatabaseConfig config = DatabaseConfig.load(file, Map.of());

        assertAll(
                () -> assertEquals("jdbc:postgresql://localhost:5432/from_file", config.url()),
                () -> assertEquals("file_user", config.user()),
                () -> assertEquals("file_password", config.password()),
                () -> assertEquals(2L, config.staffUserId()));
    }

    @Test
    void environmentVariablesOverrideTheFile() throws IOException {
        Path file = write(COMPLETE_FILE);
        Map<String, String> environment = Map.of(
                "BRIGHTPATH_DB_URL", "jdbc:postgresql://db:5432/from_env",
                "BRIGHTPATH_DB_USER", "env_user",
                "BRIGHTPATH_DB_PASSWORD", "env_password",
                "BRIGHTPATH_STAFF_USER_ID", "7");

        DatabaseConfig config = DatabaseConfig.load(file, environment);

        assertEquals(new DatabaseConfig("jdbc:postgresql://db:5432/from_env", "env_user", "env_password", 7L), config);
    }

    @Test
    void blankEnvironmentVariableFallsBackToTheFile() throws IOException {
        Path file = write(COMPLETE_FILE);

        DatabaseConfig config = DatabaseConfig.load(file, Map.of("BRIGHTPATH_DB_USER", "   "));

        assertEquals("file_user", config.user());
    }

    @Test
    void emptyPasswordMeansNoPasswordSoTheDriverCanUsePgpass() throws IOException {
        Path file = write(COMPLETE_FILE.replace("db.password=file_password", "db.password="));

        DatabaseConfig config = DatabaseConfig.load(file, Map.of());

        assertNull(config.password());
    }

    @Test
    void worksWithoutAFileWhenTheEnvironmentGivesEverySetting() {
        Map<String, String> environment = Map.of(
                "BRIGHTPATH_DB_URL", "jdbc:postgresql://localhost:5432/env_only",
                "BRIGHTPATH_DB_USER", "env_user",
                "BRIGHTPATH_STAFF_USER_ID", "3");

        DatabaseConfig config = DatabaseConfig.load(folder.resolve("missing.properties"), environment);

        assertEquals(new DatabaseConfig("jdbc:postgresql://localhost:5432/env_only", "env_user", null, 3L), config);
    }

    @ParameterizedTest(name = "missing {0}")
    @ValueSource(strings = {"db.url", "db.user", "app.staff-user-id"})
    void refusesConfigurationWithARequiredSettingMissing(String key) throws IOException {
        Path file = write(COMPLETE_FILE.lines()
                .filter(line -> !line.startsWith(key + "="))
                .reduce("", (text, line) -> text + line + "\n"));

        IllegalStateException error = assertThrows(IllegalStateException.class,
                () -> DatabaseConfig.load(file, Map.of()));

        assertTrue(error.getMessage().contains(key), "message should name " + key + ": " + error.getMessage());
    }

    @Test
    void refusesAStaffUserIdThatIsNotANumber() throws IOException {
        Path file = write(COMPLETE_FILE.replace("app.staff-user-id=2", "app.staff-user-id=manager"));

        IllegalStateException error = assertThrows(IllegalStateException.class,
                () -> DatabaseConfig.load(file, Map.of()));

        assertTrue(error.getMessage().contains("app.staff-user-id"), error.getMessage());
    }

    @Test
    void toStringNeverShowsThePassword() throws IOException {
        DatabaseConfig config = DatabaseConfig.load(write(COMPLETE_FILE), Map.of());

        assertFalse(config.toString().contains("file_password"), config.toString());
    }

    private Path write(String content) throws IOException {
        Path file = folder.resolve("database.properties");
        Files.writeString(file, content);
        return file;
    }
}
