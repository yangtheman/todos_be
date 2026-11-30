package com.example.todos.usecase;

/** Input for {@link UpdateTodo}. A null field means "leave unchanged". */
public record UpdateTodoInput(long id, String title, String description, Boolean completed) {

    boolean isEmpty() {
        return title == null && description == null && completed == null;
    }
}
