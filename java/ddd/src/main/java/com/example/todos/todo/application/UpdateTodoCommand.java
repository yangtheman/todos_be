package com.example.todos.todo.application;

/** A null field means "not part of this update". */
public record UpdateTodoCommand(long id, String title, String description, Boolean completed) {
}
