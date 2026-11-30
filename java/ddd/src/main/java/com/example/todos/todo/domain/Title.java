package com.example.todos.todo.domain;

/** A trimmed, non-blank title of at most 200 characters. An invalid Title cannot be constructed. */
public record Title(String value) {

    public static final int MAX_LENGTH = 200;

    public Title {
        if (value == null) {
            throw new DomainValidationException("title is required");
        }
        value = value.strip();
        if (value.isEmpty()) {
            throw new DomainValidationException("title must not be blank");
        }
        // Count Unicode code points, not UTF-16 units, so an emoji is one character.
        if (value.codePointCount(0, value.length()) > MAX_LENGTH) {
            throw new DomainValidationException("title must be at most " + MAX_LENGTH + " characters");
        }
    }
}
