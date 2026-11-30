package com.example.todos.todo.domain;

/** Free text of at most 2000 characters. May be empty. */
public record Description(String value) {

    public static final int MAX_LENGTH = 2000;
    public static final Description EMPTY = new Description("");

    public Description {
        if (value == null) {
            throw new DomainValidationException("description must not be null");
        }
        if (value.codePointCount(0, value.length()) > MAX_LENGTH) {
            throw new DomainValidationException("description must be at most " + MAX_LENGTH + " characters");
        }
    }
}
