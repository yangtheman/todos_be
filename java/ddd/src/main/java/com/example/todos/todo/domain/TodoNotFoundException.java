package com.example.todos.todo.domain;

public class TodoNotFoundException extends RuntimeException {

    public TodoNotFoundException(TodoId id) {
        super("todo " + id.value() + " not found");
    }
}
