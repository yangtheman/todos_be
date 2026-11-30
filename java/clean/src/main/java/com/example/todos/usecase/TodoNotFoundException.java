package com.example.todos.usecase;

public class TodoNotFoundException extends RuntimeException {

    public TodoNotFoundException(long id) {
        super("todo " + id + " not found");
    }
}
