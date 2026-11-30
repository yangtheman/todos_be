package com.example.todos.todo.infrastructure.web;

import com.example.todos.todo.domain.Todo;
import com.fasterxml.jackson.annotation.JsonProperty;

import java.time.Instant;

/** JSON shape of a todo. Unwraps value objects into plain fields. */
public record TodoResponse(
        long id,
        String title,
        String description,
        boolean completed,
        @JsonProperty("created_at") Instant createdAt,
        @JsonProperty("updated_at") Instant updatedAt) {

    static TodoResponse from(Todo todo) {
        return new TodoResponse(
                todo.id().value(),
                todo.title().value(),
                todo.description().value(),
                todo.isCompleted(),
                todo.createdAt(),
                todo.updatedAt());
    }
}
