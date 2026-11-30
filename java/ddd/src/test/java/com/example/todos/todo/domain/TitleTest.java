package com.example.todos.todo.domain;

import org.junit.jupiter.api.Test;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

class TitleTest {

    @Test
    void trimsWhitespace() {
        assertEquals("Buy milk", new Title("  Buy milk  ").value());
    }

    @Test
    void rejectsMissingOrBlank() {
        assertThrows(DomainValidationException.class, () -> new Title(null));
        assertThrows(DomainValidationException.class, () -> new Title("   "));
    }

    @Test
    void enforcesLengthLimit() {
        assertEquals(200, new Title("a".repeat(200)).value().length());
        assertThrows(DomainValidationException.class, () -> new Title("a".repeat(201)));
    }

    @Test
    void descriptionEnforcesLengthLimit() {
        assertEquals(2000, new Description("d".repeat(2000)).value().length());
        assertThrows(DomainValidationException.class, () -> new Description("d".repeat(2001)));
    }
}
