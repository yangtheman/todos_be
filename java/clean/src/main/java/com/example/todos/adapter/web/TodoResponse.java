package com.example.todos.adapter.web;

import com.example.todos.usecase.TodoOutput;
import com.fasterxml.jackson.annotation.JsonProperty;

import java.time.Instant;

/** Presenter: the JSON shape of a todo. */
public record TodoResponse(
        long id,
        String title,
        String description,
        boolean completed,
        @JsonProperty("created_at") Instant createdAt,
        @JsonProperty("updated_at") Instant updatedAt) {

    static TodoResponse from(TodoOutput todo) {
        return new TodoResponse(
                todo.id(),
                todo.title(),
                todo.description(),
                todo.completed(),
                todo.createdAt(),
                todo.updatedAt());
    }
}
