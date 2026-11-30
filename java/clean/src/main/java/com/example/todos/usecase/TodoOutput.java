package com.example.todos.usecase;

import com.example.todos.entity.Todo;

import java.time.Instant;

/** Output DTO returned by every use case that yields a todo. */
public record TodoOutput(
        long id,
        String title,
        String description,
        boolean completed,
        Instant createdAt,
        Instant updatedAt) {

    static TodoOutput from(Todo todo) {
        return new TodoOutput(
                todo.id(),
                todo.title(),
                todo.description(),
                todo.completed(),
                todo.createdAt(),
                todo.updatedAt());
    }
}
