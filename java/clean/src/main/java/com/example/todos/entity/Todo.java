package com.example.todos.entity;

import java.time.Instant;
import java.util.Objects;

/**
 * A todo item. Immutable: changes produce a new instance, and the compact
 * constructor enforces the title and description rules on every instance.
 */
public record Todo(
        long id,
        String title,
        String description,
        boolean completed,
        Instant createdAt,
        Instant updatedAt) {

    public static final int MAX_TITLE_LENGTH = 200;
    public static final int MAX_DESCRIPTION_LENGTH = 2000;

    public Todo {
        title = validTitle(title);
        description = validDescription(description);
        Objects.requireNonNull(createdAt, "createdAt");
        Objects.requireNonNull(updatedAt, "updatedAt");
    }

    public static Todo create(long id, String title, String description, Instant now) {
        return new Todo(id, title, description, false, now, now);
    }

    /** Returns the trimmed title, or throws if it is missing, blank, or too long. */
    public static String validTitle(String title) {
        if (title == null) {
            throw new ValidationException("title is required");
        }
        String trimmed = title.strip();
        if (trimmed.isEmpty()) {
            throw new ValidationException("title must not be blank");
        }
        if (length(trimmed) > MAX_TITLE_LENGTH) {
            throw new ValidationException("title must be at most " + MAX_TITLE_LENGTH + " characters");
        }
        return trimmed;
    }

    /** Returns the description, defaulting to "", or throws if it is too long. */
    public static String validDescription(String description) {
        if (description == null) {
            return "";
        }
        if (length(description) > MAX_DESCRIPTION_LENGTH) {
            throw new ValidationException("description must be at most " + MAX_DESCRIPTION_LENGTH + " characters");
        }
        return description;
    }

    // Counts Unicode code points, not UTF-16 units, so an emoji is one character.
    private static int length(String s) {
        return s.codePointCount(0, s.length());
    }
}
