package com.example.todos.todo.application;

/** {@code description} may be null, meaning empty. */
public record CreateTodoCommand(String title, String description) {
}
