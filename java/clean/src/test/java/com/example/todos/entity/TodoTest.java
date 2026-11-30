package com.example.todos.entity;

import org.junit.jupiter.api.Test;

import java.time.Instant;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;

class TodoTest {

    private static final Instant NOW = Instant.parse("2026-11-26T10:00:00Z");

    @Test
    void createTrimsTitleAndDefaultsFields() {
        Todo todo = Todo.create(1, "  Buy milk  ", null, NOW);

        assertEquals("Buy milk", todo.title());
        assertEquals("", todo.description());
        assertFalse(todo.completed());
        assertEquals(NOW, todo.createdAt());
        assertEquals(NOW, todo.updatedAt());
    }

    @Test
    void rejectsMissingOrBlankTitle() {
        assertThrows(ValidationException.class, () -> Todo.create(1, null, "", NOW));
        assertThrows(ValidationException.class, () -> Todo.create(1, "   ", "", NOW));
    }

    @Test
    void enforcesTitleLengthLimit() {
        Todo.create(1, "a".repeat(200), "", NOW);
        assertThrows(ValidationException.class, () -> Todo.create(1, "a".repeat(201), "", NOW));
    }

    @Test
    void enforcesDescriptionLengthLimit() {
        Todo.create(1, "t", "d".repeat(2000), NOW);
        assertThrows(ValidationException.class, () -> Todo.create(1, "t", "d".repeat(2001), NOW));
    }
}
