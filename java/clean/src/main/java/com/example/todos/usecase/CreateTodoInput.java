package com.example.todos.usecase;

/** Input for {@link CreateTodo}. {@code description} may be null (defaults to ""). */
public record CreateTodoInput(String title, String description) {
}
